import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:clearscan/data/database_helper.dart';
import 'package:clearscan/data/scan_repository.dart';
import 'package:clearscan/models/scan_mode.dart';
import 'package:clearscan/models/scan_set.dart';

import 'test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpTestEnvironment();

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
}
