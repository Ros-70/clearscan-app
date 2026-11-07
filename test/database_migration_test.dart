import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:clearscan/data/database_helper.dart';

import 'test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final tempDir = setUpTestEnvironment();

  test('upgrading from schema v1 (no tags column) adds tags without data loss', () async {
    final dbPath = p.join(tempDir.path, 'migration_test.db');
    if (File(dbPath).existsSync()) {
      File(dbPath).deleteSync();
    }

    // Simulate a v1 database, as it existed before tags were added.
    final v1 = await openDatabase(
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
            pageOrder INTEGER NOT NULL
          )
        ''');
      },
    );
    await v1.insert('scan_sets', {
      'id': 'pre-existing',
      'name': 'From before the upgrade',
      'mode': 'document',
      'createdAt': 0,
      'recognizedText': 'kept me',
    });
    await v1.close();

    // Now open it the way the real app does (DatabaseHelper.openAt runs the
    // app's actual onUpgrade), at the current schema version.
    final upgraded = await DatabaseHelper.instance.openAt(dbPath);

    final rows = await upgraded.query('scan_sets', where: 'id = ?', whereArgs: ['pre-existing']);
    expect(rows, hasLength(1));
    expect(rows.first['name'], 'From before the upgrade');
    expect(rows.first['recognizedText'], 'kept me');
    expect(rows.first['tags'], ''); // new column, default applied, nothing lost
  });
}
