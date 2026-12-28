import 'dart:io';

import 'package:clearscan/app_state.dart';
import 'package:clearscan/data/database_helper.dart';
import 'package:clearscan/data/scan_repository.dart';
import 'package:clearscan/main.dart';
import 'package:clearscan/models/scan_mode.dart';
import 'package:clearscan/models/scan_set.dart';
import 'package:clearscan/screens/adjust_screen.dart';
import 'package:clearscan/screens/page_viewer_screen.dart';
import 'package:clearscan/screens/scan_detail_screen.dart';
import 'package:clearscan/screens/settings_screen.dart';
import 'package:clearscan/screens/text_editor_screen.dart';
import 'package:clearscan/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite/sqflite.dart';

import 'test_support.dart';

void main() {
  final temp = setUpTestEnvironment();
  final repo = ScanRepository();
  final nativeCalls = <MethodCall>[];

  setUpAll(loadRealFonts);
  setUp(() async {
    nativeCalls.clear();
    await DatabaseHelper.instance.openAt(inMemoryDatabasePath);
  });

  /// Real files and SQLite answer on the real clock, not the test's fake one.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
      await tester.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> show(WidgetTester tester, Widget? screen, {double textScale = 1}) async {
    tester.view
      ..physicalSize = const Size(1440, 3168)
      ..devicePixelRatio = 3.5
      ..padding = const FakeViewPadding(top: 120, bottom: 160)
      ..viewPadding = const FakeViewPadding(top: 120, bottom: 160);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    for (final name in ['document_scanner', 'folder_storage', 'contacts']) {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(MethodChannel('com.skeptonic.clearscan/$name'),
          (call) async {
        nativeCalls.add(call);
        return null;
      });
    }
    final state = AppState();
    await tester.pumpWidget(screen == null
        ? ClearScanApp(appState: state)
        : ChangeNotifierProvider.value(value: state, child: MaterialApp(theme: AppTheme.light, home: screen)));
    await settle(tester);
  }

  Future<ScanSet> seed(WidgetTester tester, String name,
          {ScanMode mode = ScanMode.document, List<String> tags = const [], String text = '', int pages = 1}) async =>
      (await tester.runAsync(() async {
        final scan = await repo.createScan(
            mode, [for (var i = 0; i < pages; i++) writeJpeg(temp, 'p$i.jpg', gray: 90 + i * 60)], name: name);
        await repo.updateTags(scan.id, tags);
        await repo.updateRecognizedText(scan.id, text);
        return (await repo.getScanSet(scan.id))!;
      }))!;

  Future<ScanSet?> stored(WidgetTester tester, String id) => tester.runAsync<ScanSet?>(() => repo.getScanSet(id));

  testWidgets('an empty library explains what to do', (tester) async {
    await show(tester, null);
    expect(find.text('No scans yet'), findsOneWidget);
    await tester.tap(find.text('Scan'));
    await settle(tester);
    for (final mode in ['Document scan', 'Business card', 'Plain photo']) {
      expect(find.text(mode).hitTestable(), findsOneWidget);
    }
  });

  testWidgets('library search looks in names, tags and text; tags filter; all views work', (tester) async {
    await seed(tester, 'Gas bill', tags: ['home'], text: 'Amount due 42');
    await seed(tester, 'Lease', tags: ['legal']);
    await show(tester, null);
    expect(find.text('Gas bill'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'amount');
    await settle(tester);
    expect((find.text('Gas bill').evaluate().length, find.text('Lease').evaluate().length), (1, 0));
    await tester.enterText(find.byType(TextField), 'zzz');
    await settle(tester);
    expect(find.text('Nothing found'), findsOneWidget);
    await tester.tap(find.byTooltip('Clear search'));
    await settle(tester);
    await tester.tap(find.widgetWithText(ChoiceChip, 'legal'));
    await settle(tester);
    expect((find.text('Gas bill').evaluate().length, find.text('Lease').evaluate().length), (0, 1));
    await tester.tap(find.widgetWithText(ChoiceChip, 'All'));
    await settle(tester);

    for (final choice in ['Grid', 'Details', 'Name', 'Group by tag']) {
      await tester.tap(find.byTooltip('View options'));
      await settle(tester);
      await tester.tap(find.text(choice).last);
      await settle(tester);
      expect(find.text('Gas bill'), findsOneWidget, reason: choice);
    }
    expect(find.text('home (1)'), findsOneWidget);
  });

  testWidgets('a scan can be renamed and tagged, and is saved without a save button', (tester) async {
    final scan = await seed(tester, 'Old name', text: 'Hello');
    await show(tester, ScanDetailScreen(scanSetId: scan.id));
    await tester.tap(find.text('Old name'));
    await settle(tester);
    await tester.enterText(find.byType(TextField), 'New name');
    await tester.tap(find.widgetWithText(TextButton, 'Rename'));
    await settle(tester);
    await tester.tap(find.text('Add tag'));
    await settle(tester);
    await tester.enterText(find.byType(TextField), 'Tax, 2024');
    await tester.tap(find.widgetWithText(TextButton, 'Add'));
    await settle(tester);
    final now = (await stored(tester, scan.id))!;
    expect((now.name, now.tags.join('|')), ('New name', '2024|tax'));
  });

  testWidgets('business card edits save as you type and can go to contacts', (tester) async {
    final scan = await seed(tester, 'Card', mode: ScanMode.card);
    await show(tester, ScanDetailScreen(scanSetId: scan.id));
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Jane Doe');
    await settle(tester);
    expect((await stored(tester, scan.id))!.cardFields!.name, 'Jane Doe');
    await tester.scrollUntilVisible(find.text('Add to phone contacts'), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Add to phone contacts'));
    await settle(tester);
    expect(nativeCalls.last.arguments, containsPair('name', 'Jane Doe'));
  });

  testWidgets('leaving the text editor straight after typing keeps the change', (tester) async {
    final scan = await seed(tester, 'Doc', text: 'teh');
    await show(tester, ScanDetailScreen(scanSetId: scan.id));
    await tester.tap(find.byTooltip('Edit text'));
    await settle(tester);
    expect(find.byType(TextEditorScreen), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'the');
    await tester.pageBack();
    await settle(tester);
    expect(find.text('the'), findsOneWidget);
    expect((await stored(tester, scan.id))!.recognizedText, 'the');
  });

  testWidgets('reading again warns before replacing text', (tester) async {
    final scan = await seed(tester, 'Doc', text: 'typed by hand');
    await show(tester, ScanDetailScreen(scanSetId: scan.id));
    await tester.tap(find.text('Handwriting'));
    await settle(tester);
    expect(find.text('Read the pages again?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    expect((await stored(tester, scan.id))!.recognizedText, 'typed by hand');
  });

  testWidgets('pages can be reordered and deleted, but never the last one', (tester) async {
    final scan = await seed(tester, 'Doc', pages: 2);
    final [a, b] = [for (final p in scan.pages) p.imagePath];
    await show(tester, PageViewerScreen(scanSetId: scan.id, initialPage: 0));
    expect(find.text('Page 1 of 2'), findsOneWidget);
    await tester.tap(find.text('Later'));
    await settle(tester);
    expect([for (final p in (await stored(tester, scan.id))!.pages) p.imagePath], [b, a]);
    await tester.tap(find.text('Delete'));
    await settle(tester);
    await tester.tap(find.text('Delete').last);
    await settle(tester);
    expect([for (final p in (await stored(tester, scan.id))!.pages) p.imagePath], [b]);
    await tester.tap(find.text('Delete'));
    await settle(tester);
    expect((await stored(tester, scan.id))!.pages, hasLength(1));
  });

  testWidgets('adjusting rewrites the page and keeps the original', (tester) async {
    final scan = await seed(tester, 'Doc', pages: 2);
    final path = scan.pages.first.imagePath;
    final before = File(path).readAsBytesSync();
    await show(tester, AdjustScreen(imagePath: path, allPaths: [for (final p in scan.pages) p.imagePath]));
    await settle(tester);
    await tester.tap(find.text('Document'));
    await settle(tester);
    await tester.tap(find.text('Apply'));
    await settle(tester);
    await settle(tester);
    expect(File(path).readAsBytesSync(), isNot(before));
    expect(File(path.replaceFirst('.jpg', '.orig.jpg')).readAsBytesSync(), before);
  });

  testWidgets('the export sheet offers formats, and Word only when there is text', (tester) async {
    final scan = await seed(tester, 'Doc');
    await show(tester, ScanDetailScreen(scanSetId: scan.id));
    await tester.tap(find.text('Export'));
    await settle(tester);
    expect(find.text('Share').hitTestable(), findsOneWidget);
    expect(find.text('This scan has no text yet'), findsOneWidget);
    await tester.tap(find.text('PDF'));
    await settle(tester);
    expect(tester.widget<FilledButton>(find.ancestor(of: find.text('Share'), matching: find.bySubtype<FilledButton>())).onPressed,
        isNull);
  });

  testWidgets('settings: scanner test reports, and the end clears the navigation bar', (tester) async {
    await show(tester, const SettingsScreen());
    await tester.scrollUntilVisible(find.text('Test'), 200);
    await tester.tap(find.text('Test'));
    await settle(tester);
    expect(find.textContaining('Working. Last opened'), findsOneWidget);
    await tester.scrollUntilVisible(find.textContaining('Licences'), 400);
    await tester.drag(find.byType(ListView), const Offset(0, -2000));
    await settle(tester);
    expect(tester.getBottomLeft(find.textContaining('Licences')).dy, lessThan((3168 - 160) / 3.5));
  });

  testWidgets('nothing overflows with the largest text size', (tester) async {
    final scan = await seed(tester, 'A rather long scan name that will need to wrap', tags: ['one', 'two'], pages: 2);
    await show(tester, null, textScale: 2);
    await show(tester, ScanDetailScreen(scanSetId: scan.id), textScale: 2);
    await show(tester, PageViewerScreen(scanSetId: scan.id, initialPage: 0), textScale: 2);
    await show(tester, AdjustScreen(imagePath: scan.pages.first.imagePath), textScale: 2);
    await show(tester, const SettingsScreen(), textScale: 2);
  });
}
