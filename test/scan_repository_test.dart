import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:clearscan/data/database_helper.dart';
import 'package:clearscan/data/scan_repository.dart';
import 'package:clearscan/models/scan_mode.dart';
import 'package:clearscan/models/scan_set.dart';
import 'package:clearscan/services/image_filters.dart';
import 'package:clearscan/services/native.dart';
import 'package:clearscan/services/page_store.dart';

import 'test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final temp = setUpTestEnvironment();

  late ScanRepository repo;

  setUp(() async {
    final helper = DatabaseHelper.instance;
    await helper.openAt(inMemoryDatabasePath);
    repo = ScanRepository(helper: helper);
  });

  test('saving and reloading a scan-set keeps its pages and recognized text', () async {
    final scanSet = ScanSet(
      id: 'scan-1',
      name: 'Test Document',
      mode: ScanMode.document,
      createdAt: DateTime(2026, 1, 1, 9, 30),
      recognizedText: 'Hello, this is the recognized text.',
      pages: [
        ScanPage(scanSetId: 'scan-1', imagePath: '/tmp/page1.jpg', pageOrder: 0),
        ScanPage(scanSetId: 'scan-1', imagePath: '/tmp/page2.jpg', pageOrder: 1),
      ],
    );

    await repo.saveScanSet(scanSet);
    final reloaded = await repo.getScanSet('scan-1');

    expect(reloaded, isNotNull);
    expect(reloaded!.name, 'Test Document');
    expect(reloaded.recognizedText, 'Hello, this is the recognized text.');
    expect(reloaded.pages.length, 2);
    expect(reloaded.pages[0].imagePath, '/tmp/page1.jpg');
    expect(reloaded.pages[1].imagePath, '/tmp/page2.jpg');
  });

  test('business card fields survive a round trip', () async {
    final scanSet = ScanSet(
      id: 'scan-2',
      name: 'Card',
      mode: ScanMode.card,
      createdAt: DateTime(2026, 2, 2),
      cardFields: const CardFields(name: 'Jane Doe', company: 'Acme', phone: '555-1234', email: 'jane@acme.com'),
    );

    await repo.saveScanSet(scanSet);
    final reloaded = await repo.getScanSet('scan-2');

    expect(reloaded!.cardFields, isNotNull);
    expect(reloaded.cardFields!.name, 'Jane Doe');
    expect(reloaded.cardFields!.company, 'Acme');
    expect(reloaded.cardFields!.phone, '555-1234');
    expect(reloaded.cardFields!.email, 'jane@acme.com');
  });

  test('deleteScanSet removes the scan-set and its pages', () async {
    final scanSet = ScanSet(
      id: 'scan-3',
      name: 'Temp',
      mode: ScanMode.photo,
      createdAt: DateTime.now(),
      pages: [ScanPage(scanSetId: 'scan-3', imagePath: '/tmp/p.jpg', pageOrder: 0)],
    );
    await repo.saveScanSet(scanSet);
    await repo.deleteScanSet('scan-3');
    final reloaded = await repo.getScanSet('scan-3');
    expect(reloaded, isNull);
  });

  test('listScanSets returns newest first', () async {
    await repo.saveScanSet(ScanSet(
      id: 'older',
      name: 'Older',
      mode: ScanMode.photo,
      createdAt: DateTime(2020, 1, 1),
    ));
    await repo.saveScanSet(ScanSet(
      id: 'newer',
      name: 'Newer',
      mode: ScanMode.photo,
      createdAt: DateTime(2024, 1, 1),
    ));
    final list = await repo.listScanSets();
    expect(list.first.id, 'newer');
  });

  test('tags survive a round trip and allTags/updateTags work', () async {
    final scanSet = ScanSet(
      id: 'scan-tags',
      name: 'Tagged',
      mode: ScanMode.photo,
      createdAt: DateTime.now(),
      tags: const ['Receipts', 'Taxes'],
    );
    await repo.saveScanSet(scanSet);

    final reloaded = await repo.getScanSet('scan-tags');
    expect(reloaded!.tags, ['receipts', 'taxes']);

    expect(await repo.allTags(), ['receipts', 'taxes']);

    await repo.updateTags('scan-tags', ['2024']);
    final afterUpdate = await repo.getScanSet('scan-tags');
    expect(afterUpdate!.tags, ['2024']);
  });

  test('updateRecognizedText and updateCardFields persist edits', () async {
    await repo.saveScanSet(ScanSet(
      id: 'edit-text',
      name: 'Doc',
      mode: ScanMode.document,
      createdAt: DateTime.now(),
      recognizedText: 'original',
    ));
    await repo.updateRecognizedText('edit-text', 'edited text');
    expect((await repo.getScanSet('edit-text'))!.recognizedText, 'edited text');

    await repo.saveScanSet(ScanSet(
      id: 'edit-card',
      name: 'Card',
      mode: ScanMode.card,
      createdAt: DateTime.now(),
      cardFields: const CardFields(name: 'A', company: 'B', phone: 'C', email: 'D'),
    ));
    await repo.updateCardFields('edit-card', const CardFields(name: 'Z', company: 'Y', phone: 'X', email: 'W'));
    final card = await repo.getScanSet('edit-card');
    expect(card!.cardFields!.name, 'Z');
    expect(card.cardFields!.email, 'W');
  });

  group('page files', () {
    test('scanned pages are moved out of the cache, leaving no copies behind', () async {
      final cache = [writeJpeg(temp, 'cache1.jpg'), writeJpeg(temp, 'cache2.jpg')];
      final scan = await repo.createScan(ScanMode.document, [for (final c in cache) CapturedPage(c)], name: 'S');
      expect(cache.any((path) => File(path).existsSync()), isFalse);
      final pages = (await repo.getScanSet(scan.id))!.pages;
      expect(pages, hasLength(2));
      expect(pages.every((p) => File(p.imagePath).existsSync()), isTrue);
    });

    test('adding, reordering and removing pages', () async {
      final scan = await repo.createScan(ScanMode.photo, [CapturedPage(writeJpeg(temp, 'a.jpg'))], name: 'S');
      await repo.addPages(scan.id, [CapturedPage(writeJpeg(temp, 'b.jpg'))]);
      Future<List<String>> paths() async => [for (final p in (await repo.getScanSet(scan.id))!.pages) p.imagePath];
      final [a, b] = await paths();
      await repo.setPageOrder(scan.id, [b, a]);
      expect(await paths(), [b, a]);
      await repo.removePage(scan.id, b);
      expect(await paths(), [a]);
      expect(File(b).existsSync(), isFalse);
    });

    test('deleting a scan deletes its pictures, including edit leftovers', () async {
      final scan = await repo.createScan(ScanMode.photo, [CapturedPage(writeJpeg(temp, 'c.jpg'))], name: 'S');
      final path = scan.pages.single.imagePath;
      await PageStore().applyEdit(path, const PageEdit(filter: ScanFilter.sepia));
      final id = path.split('/').last.split('.').first;
      Iterable<FileSystemEntity> files() => File(path).parent.listSync().where((f) => f.path.contains(id));
      expect(files(), hasLength(3));
      await repo.deleteScanSet(scan.id);
      expect(files(), isEmpty);
    });

    test('a scanned page can be cropped again, keeping its look', () async {
      final photo = writeJpeg(temp, 'photo.jpg', width: 200, height: 300);
      const corners = [Offset(0.1, 0.1), Offset(0.9, 0.1), Offset(0.9, 0.9), Offset(0.1, 0.9)];
      final scan = await repo.createScan(
          ScanMode.document, [CapturedPage(writeJpeg(temp, 'cut.jpg'), photo: photo, corners: corners)], name: 'S');
      expect(File(photo).existsSync(), isFalse);
      final path = scan.pages.single.imagePath;
      final store = PageStore();
      await store.applyEdit(path, const PageEdit(brightness: 20));

      final crop = (await store.cropOf(path))!;
      expect(crop.corners, corners);
      expect(File(crop.photo!).existsSync(), isTrue);
      final recut = writeJpeg(temp, 'recut.jpg', width: 90, height: 40);
      final recutBytes = File(recut).readAsBytesSync();
      await store.recrop(path, CapturedPage(recut, photo: crop.photo, corners: corners.reversed.toList()));

      expect((await store.cropOf(path))!.corners, corners.reversed);
      expect((await store.editOf(path)).brightness, 20);
      expect(store.originalOf(path).readAsBytesSync(), recutBytes);
      expect(File(recut).existsSync(), isFalse);
      await repo.deleteScanSet(scan.id);
      expect(File(crop.photo!).existsSync(), isFalse);
    });

    test('an edit can be changed and fully undone', () async {
      final scan = await repo.createScan(ScanMode.photo, [CapturedPage(writeJpeg(temp, 'd.jpg'))], name: 'S');
      final path = scan.pages.single.imagePath;
      final original = File(path).readAsBytesSync();
      final store = PageStore();
      await store.applyEdit(path, const PageEdit(brightness: -40));
      await store.applyEdit(path, const PageEdit(brightness: 10));
      expect(File(path).readAsBytesSync(), isNot(original));
      expect((await store.editOf(path)).brightness, 10);
      await store.applyEdit(path, const PageEdit());
      expect(File(path).readAsBytesSync(), original);
      expect(await store.editOf(path), const PageEdit());
    });

    test('start-up rescues pages v1.0 left in the cache and sweeps old strays only', () async {
      final legacy = writeJpeg(temp, 'legacy.jpg');
      await repo.saveScanSet(ScanSet(
        id: 'old',
        name: 'Old',
        mode: ScanMode.document,
        createdAt: DateTime(2026),
        pages: [
          ScanPage(scanSetId: 'old', imagePath: legacy, pageOrder: 0),
          ScanPage(scanSetId: 'old', imagePath: '/gone.jpg', pageOrder: 1),
        ],
      ));
      final pagesDir = Directory('${temp.path}/pages');
      final old = File(writeJpeg(pagesDir, 'stray-old.jpg'))..setLastModifiedSync(DateTime(2020));
      final fresh = File(writeJpeg(pagesDir, 'stray-new.jpg'));
      final cached = File(writeJpeg(temp, 'photo123.jpg'))..setLastModifiedSync(DateTime(2020));
      await repo.maintenance();
      File(legacy).deleteSync(); // Android empties the cache
      final pages = (await repo.getScanSet('old'))!.pages;
      expect(File(pages[0].imagePath).existsSync(), isTrue);
      expect(pages[1].imagePath, '/gone.jpg');
      expect((old.existsSync(), fresh.existsSync(), cached.existsSync()), (false, true, false));
    });
  });
}
