import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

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
      version: 1,
      onCreate: (db, version) async {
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
            cardEmail TEXT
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
      },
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
      version: 1,
      onCreate: (db, version) async {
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
            cardEmail TEXT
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
      },
    );
    _db = db;
    return db;
  }
}
