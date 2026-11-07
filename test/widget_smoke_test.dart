import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite/sqflite.dart';

import 'package:clearscan/app_state.dart';
import 'package:clearscan/data/database_helper.dart';
import 'package:clearscan/data/scan_repository.dart';
import 'package:clearscan/models/scan_mode.dart';
import 'package:clearscan/models/scan_session.dart';
import 'package:clearscan/models/scan_set.dart';
import 'package:clearscan/screens/contact_details_screen.dart';
import 'package:clearscan/screens/export_screen.dart';
import 'package:clearscan/screens/home_screen.dart';
import 'package:clearscan/screens/mode_picker_screen.dart';
import 'package:clearscan/screens/recognized_text_screen.dart';
import 'package:clearscan/screens/scan_detail_screen.dart';
import 'package:clearscan/screens/settings_screen.dart';

import 'test_support.dart';

Widget _wrap(Widget child) {
  return ChangeNotifierProvider(
    create: (_) => AppState(),
    child: MaterialApp(home: child),
  );
}

// Screens under test do real async I/O (sqflite via FFI) in initState/build.
// That I/O resolves on the real event loop, not the fake clock `pumpAndSettle`
// drives, so every interaction with such a screen must run inside
// `tester.runAsync` or the indeterminate loading spinner never clears and
// `pumpAndSettle` times out. See DECISIONS.md.
Future<void> _pumpAndSettleReal(WidgetTester tester, Widget widget) async {
  await tester.pumpWidget(widget);
  // Let any real async I/O kicked off by initState() (a sqflite query, for
  // instance) actually complete on the real event loop before asking the
  // fake-clock-driven pumpAndSettle to settle the tree.
  await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
  await tester.pump();
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpTestEnvironment();

  setUp(() async {
    await DatabaseHelper.instance.openAt(inMemoryDatabasePath);
  });

  testWidgets('HomeScreen renders empty state without throwing', (tester) async {
    await _pumpAndSettleReal(tester, _wrap(const HomeScreen()));
    expect(find.text('No scans yet'), findsOneWidget);
  });

  testWidgets('HomeScreen renders a saved scan tile', (tester) async {
    await tester.runAsync(() => ScanRepository().saveScanSet(ScanSet(
          id: 'seed-1',
          name: 'Seeded Scan',
          mode: ScanMode.document,
          createdAt: DateTime.now(),
          recognizedText: 'sample text',
        )));
    await _pumpAndSettleReal(tester, _wrap(const HomeScreen()));
    expect(find.text('Seeded Scan'), findsOneWidget);
  });

  testWidgets('ModePickerScreen renders all three mode cards', (tester) async {
    await _pumpAndSettleReal(tester, _wrap(const ModePickerScreen()));
    expect(find.text('Document scan'), findsOneWidget);
    expect(find.text('Business card'), findsOneWidget);
    expect(find.text('Plain photo'), findsOneWidget);
  });

  testWidgets('RecognizedTextScreen shows seeded text', (tester) async {
    final session = ScanSession(mode: ScanMode.document, recognizedText: 'Seeded OCR output');
    await _pumpAndSettleReal(tester, _wrap(RecognizedTextScreen(session: session)));
    expect(find.text('Seeded OCR output'), findsOneWidget);
  });

  testWidgets('ContactDetailsScreen pre-fills fields', (tester) async {
    final session = ScanSession(
      mode: ScanMode.card,
      cardFields: {'name': 'Jane Doe', 'company': 'Acme', 'phone': '555-1234', 'email': 'jane@acme.com'},
    );
    await _pumpAndSettleReal(tester, _wrap(ContactDetailsScreen(session: session)));
    expect(find.text('Jane Doe'), findsOneWidget);
    expect(find.text('Acme'), findsOneWidget);
  });

  testWidgets('ExportScreen renders export options', (tester) async {
    final session = ScanSession(mode: ScanMode.document, recognizedText: 'text');
    await _pumpAndSettleReal(tester, _wrap(ExportScreen(session: session)));
    expect(find.text('PDF (all pages combined)'), findsOneWidget);
    expect(find.text('JPEG / PNG (one file per page)'), findsOneWidget);
    expect(find.text('Word-compatible document (.rtf)'), findsOneWidget);
  });

  testWidgets('ScanDetailScreen renders a seeded card scan', (tester) async {
    await tester.runAsync(() => ScanRepository().saveScanSet(ScanSet(
          id: 'seed-card',
          name: 'Seeded Card',
          mode: ScanMode.card,
          createdAt: DateTime.now(),
          cardFields: const CardFields(name: 'Pat Lee', company: 'Lee Co', phone: '1', email: 'p@lee.co'),
        )));
    await _pumpAndSettleReal(tester, _wrap(const ScanDetailScreen(scanSetId: 'seed-card')));
    expect(find.text('Pat Lee'), findsOneWidget);
  });

  testWidgets('SettingsScreen renders theme options and guide', (tester) async {
    await _pumpAndSettleReal(tester, _wrap(const SettingsScreen()));
    expect(find.text('Light'), findsOneWidget);
    expect(find.text('Dark'), findsOneWidget);
    expect(find.textContaining('Google'), findsWidgets);
  });
}
