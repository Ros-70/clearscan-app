import 'package:sqflite/sqflite.dart';

import '../models/scan_set.dart';
import '../services/tags.dart';
import 'database_helper.dart';

/// Owns all reads/writes of scan-set metadata (sqflite) and the page image
/// files it references (path_provider), so a scan-set and its images are
/// always saved and deleted together.
class ScanRepository {
  final DatabaseHelper _helper;

  ScanRepository({DatabaseHelper? helper}) : _helper = helper ?? DatabaseHelper.instance;

  Future<Database> get _db async => _helper.database;

  Future<void> saveScanSet(ScanSet scanSet) async {
    final db = await _db;
    await db.transaction((txn) async {
      await txn.insert(
        'scan_sets',
        scanSet.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await txn.delete('scan_pages', where: 'scanSetId = ?', whereArgs: [scanSet.id]);
      for (final page in scanSet.pages) {
        await txn.insert('scan_pages', {
          'scanSetId': scanSet.id,
          'imagePath': page.imagePath,
          'pageOrder': page.pageOrder,
        });
      }
    });
  }

  Future<List<ScanSet>> listScanSets() async {
    final db = await _db;
    final rows = await db.query('scan_sets', orderBy: 'createdAt DESC');
    final result = <ScanSet>[];
    for (final row in rows) {
      final pages = await _pagesFor(db, row['id'] as String);
      result.add(ScanSet.fromMap(row, pages: pages));
    }
    return result;
  }

  Future<ScanSet?> getScanSet(String id) async {
    final db = await _db;
    final rows = await db.query('scan_sets', where: 'id = ?', whereArgs: [id]);
    if (rows.isEmpty) return null;
    final pages = await _pagesFor(db, id);
    return ScanSet.fromMap(rows.first, pages: pages);
  }

  Future<List<ScanPage>> _pagesFor(Database db, String scanSetId) async {
    final rows = await db.query(
      'scan_pages',
      where: 'scanSetId = ?',
      whereArgs: [scanSetId],
      orderBy: 'pageOrder ASC',
    );
    return rows.map(ScanPage.fromMap).toList();
  }

  Future<void> deleteScanSet(String id) async {
    final db = await _db;
    await db.delete('scan_pages', where: 'scanSetId = ?', whereArgs: [id]);
    await db.delete('scan_sets', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> eraseAll() async {
    final db = await _db;
    await db.delete('scan_pages');
    await db.delete('scan_sets');
  }

  /// All distinct tags across every saved scan, for autocomplete and the
  /// "group by tag" view.
  Future<List<String>> allTags() async {
    final db = await _db;
    final rows = await db.query('scan_sets', columns: ['tags']);
    final tags = <String>{};
    for (final row in rows) {
      tags.addAll(parseTags(row['tags'] as String? ?? ''));
    }
    final list = tags.toList()..sort();
    return list;
  }

  Future<void> updateTags(String scanSetId, List<String> tags) async {
    final db = await _db;
    await db.update(
      'scan_sets',
      {'tags': formatTags(tags)},
      where: 'id = ?',
      whereArgs: [scanSetId],
    );
  }

  Future<void> updateRecognizedText(String scanSetId, String text) async {
    final db = await _db;
    await db.update(
      'scan_sets',
      {'recognizedText': text},
      where: 'id = ?',
      whereArgs: [scanSetId],
    );
  }

  Future<void> updateCardFields(String scanSetId, CardFields fields) async {
    final db = await _db;
    await db.update(
      'scan_sets',
      {
        'cardName': fields.name,
        'cardCompany': fields.company,
        'cardPhone': fields.phone,
        'cardEmail': fields.email,
      },
      where: 'id = ?',
      whereArgs: [scanSetId],
    );
  }
}
