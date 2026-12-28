import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../models/scan_mode.dart';
import '../models/scan_set.dart';
import '../services/native.dart';
import '../services/page_store.dart';
import '../services/tags.dart';
import 'database_helper.dart';

/// All reads and writes of saved scans: metadata in sqflite, pictures through
/// [PageStore], kept in step with each other.
class ScanRepository {
  final DatabaseHelper _helper;
  final PageStore _pages;

  ScanRepository({DatabaseHelper? helper, PageStore? pages})
      : _helper = helper ?? DatabaseHelper.instance,
        _pages = pages ?? PageStore();

  Future<Database> get _db async => _helper.database;

  /// Imports [sources] into permanent storage and saves them as a new scan.
  Future<ScanSet> createScan(ScanMode mode, List<CapturedPage> sources, {required String name}) async {
    final paths = await _pages.import(sources);
    final id = const Uuid().v4();
    final scan = ScanSet(
      id: id,
      name: name,
      mode: mode,
      createdAt: DateTime.now(),
      pages: [for (final (i, path) in paths.indexed) ScanPage(scanSetId: id, imagePath: path, pageOrder: i)],
    );
    await saveScanSet(scan);
    await _pages.discardTemporary(sources);
    return scan;
  }

  Future<void> saveScanSet(ScanSet scanSet) async {
    final db = await _db;
    await db.transaction((txn) async {
      await txn.insert('scan_sets', scanSet.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
      await _writePages(txn, scanSet.id, [for (final page in scanSet.pages) page.imagePath]);
    });
  }

  Future<void> _writePages(Transaction txn, String id, List<String> paths) async {
    await txn.delete('scan_pages', where: 'scanSetId = ?', whereArgs: [id]);
    for (final (i, path) in paths.indexed) {
      await txn.insert('scan_pages', {'scanSetId': id, 'imagePath': path, 'pageOrder': i});
    }
  }

  /// Adds pages to the end of a scan; returns the stored paths.
  Future<List<String>> addPages(String id, List<CapturedPage> sources) async {
    final added = await _pages.import(sources);
    final current = (await getScanSet(id))?.pages ?? const [];
    await setPageOrder(id, [...current.map((e) => e.imagePath), ...added]);
    await _pages.discardTemporary(sources);
    return added;
  }

  Future<void> setPageOrder(String id, List<String> paths) async =>
      (await _db).transaction((txn) => _writePages(txn, id, paths));

  Future<void> removePage(String id, String path) async {
    final current = (await getScanSet(id))?.pages ?? const [];
    await setPageOrder(id, [
      for (final page in current)
        if (page.imagePath != path) page.imagePath,
    ]);
    await _pages.delete([path]);
  }

  Future<List<ScanSet>> listScanSets() async {
    final db = await _db;
    final byScan = <String, List<ScanPage>>{};
    for (final row in await db.query('scan_pages', orderBy: 'pageOrder ASC')) {
      final page = ScanPage.fromMap(row);
      byScan.putIfAbsent(page.scanSetId, () => []).add(page);
    }
    final rows = await db.query('scan_sets', orderBy: 'createdAt DESC');
    return [for (final row in rows) ScanSet.fromMap(row, pages: byScan[row['id']] ?? const [])];
  }

  Future<ScanSet?> getScanSet(String id) async {
    final db = await _db;
    final rows = await db.query('scan_sets', where: 'id = ?', whereArgs: [id]);
    if (rows.isEmpty) return null;
    final pages = await db.query('scan_pages', where: 'scanSetId = ?', whereArgs: [id], orderBy: 'pageOrder ASC');
    return ScanSet.fromMap(rows.first, pages: pages.map(ScanPage.fromMap).toList());
  }

  Future<void> deleteScanSet(String id) async {
    final scan = await getScanSet(id);
    await (await _db).transaction((txn) async {
      await txn.delete('scan_pages', where: 'scanSetId = ?', whereArgs: [id]);
      await txn.delete('scan_sets', where: 'id = ?', whereArgs: [id]);
    });
    if (scan != null) await _pages.delete(scan.pages.map((e) => e.imagePath));
    await _deleteLegacyExports(id);
  }

  Future<void> eraseAll() async {
    final scans = await listScanSets();
    await (await _db).transaction((txn) async {
      await txn.delete('scan_pages');
      await txn.delete('scan_sets');
    });
    await _pages.delete([for (final s in scans) ...s.pages.map((e) => e.imagePath)]);
    await _deleteLegacyExports(null);
  }

  /// Version 1.0 kept a permanent copy of every export here.
  Future<void> _deleteLegacyExports(String? id) async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, 'exports', id ?? ''));
    if (await dir.exists()) await dir.delete(recursive: true);
  }

  Future<List<String>> allTags() async {
    final rows = await (await _db).query('scan_sets', columns: ['tags']);
    return {for (final row in rows) ...parseTags(row['tags'] as String? ?? '')}.toList()..sort();
  }

  Future<void> _update(String id, Map<String, Object?> values) async =>
      (await _db).update('scan_sets', values, where: 'id = ?', whereArgs: [id]);

  Future<void> rename(String id, String name) => _update(id, {'name': name});

  Future<void> updateTags(String id, List<String> tags) => _update(id, {'tags': formatTags(tags)});

  Future<void> updateRecognizedText(String id, String text) => _update(id, {'recognizedText': text});

  Future<void> updateCardFields(String id, CardFields fields) => _update(id, {
        'cardName': fields.name,
        'cardCompany': fields.company,
        'cardPhone': fields.phone,
        'cardEmail': fields.email,
      });

  /// Run once at start-up. Version 1.0 left scanned pages in Android's cache,
  /// which can be cleared at any time; this moves any survivors to safety, then
  /// removes picture files that no longer belong to a scan.
  Future<void> maintenance() async {
    final db = await _db;
    for (final row in await db.query('scan_pages')) {
      final path = row['imagePath'] as String;
      if (await _pages.owns(path) || !await File(path).exists()) continue;
      final moved = await _pages.import([CapturedPage(path)]);
      await db.update('scan_pages', {'imagePath': moved.single}, where: 'id = ?', whereArgs: [row['id']]);
    }
    final rows = await db.query('scan_pages', columns: ['imagePath']);
    await _pages.sweep({for (final row in rows) row['imagePath'] as String});
  }
}
