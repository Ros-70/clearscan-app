import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

const int kSchemaVersion = 2;

Future<void> _createSchema(Database db) async {
  await db.execute('''
    CREATE TABLE scan_sets (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      mode TEXT NOT NULL,
      createdAt INTEGER NOT NULL,
      recognizedText TEXT NOT NULL DEFAULT '',
      cardName TEXT,
      cardCompany TEXT,
      cardPhone TEXT,
      cardEmail TEXT,
      tags TEXT NOT NULL DEFAULT ''
    )
  ''');
  await db.execute('''
    CREATE TABLE scan_pages (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      scanSetId TEXT NOT NULL,
      imagePath TEXT NOT NULL,
      pageOrder INTEGER NOT NULL,
      FOREIGN KEY (scanSetId) REFERENCES scan_sets(id) ON DELETE CASCADE
    )
  ''');
}

Future<void> _upgradeSchema(Database db, int oldVersion, int newVersion) async {
  if (oldVersion < 2) {
    await db.execute("ALTER TABLE scan_sets ADD COLUMN tags TEXT NOT NULL DEFAULT ''");
  }
}

class DatabaseHelper {
  DatabaseHelper._();
  static final DatabaseHelper instance = DatabaseHelper._();

  Database? _db;

  Future<Database> get database async {
    _db ??= await _open();
    return _db!;
  }

  Future<Database> _open() async {
    final dir = await getApplicationDocumentsDirectory();
    final dbPath = p.join(dir.path, 'clearscan.db');
    return openDatabase(
      dbPath,
      version: kSchemaVersion,
      onCreate: (db, version) => _createSchema(db),
      onUpgrade: _upgradeSchema,
    );
  }

  /// Used by tests to get an isolated database per test run. Closes any
  /// previously opened database first so tests don't leak state into each
  /// other through a cached connection.
  Future<Database> openAt(String path) async {
    if (_db != null) {
      await _db!.close();
      _db = null;
    }
    final db = await openDatabase(
      path,
      version: kSchemaVersion,
      onCreate: (db, version) => _createSchema(db),
      onUpgrade: _upgradeSchema,
    );
    _db = db;
    return db;
  }
}
