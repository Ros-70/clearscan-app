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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpTestEnvironment();

  setUp(() async {
    await DatabaseHelper.instance.openAt(inMemoryDatabasePath);
  });

  testWidgets('HomeScreen renders empty state without throwing', (tester) async {
    await tester.pumpWidget(_wrap(const HomeScreen()));
    await tester.pumpAndSettle();
    expect(find.text('No scans yet'), findsOneWidget);
  });

  testWidgets('HomeScreen renders a saved scan tile', (tester) async {
    await ScanRepository().saveScanSet(ScanSet(
      id: 'seed-1',
      name: 'Seeded Scan',
      mode: ScanMode.document,
      createdAt: DateTime.now(),
      recognizedText: 'sample text',
    ));
    await tester.pumpWidget(_wrap(const HomeScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Seeded Scan'), findsOneWidget);
  });

  testWidgets('ModePickerScreen renders all three mode cards', (tester) async {
    await tester.pumpWidget(_wrap(const ModePickerScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Document scan'), findsOneWidget);
    expect(find.text('Business card'), findsOneWidget);
    expect(find.text('Plain photo'), findsOneWidget);
  });

  testWidgets('RecognizedTextScreen shows seeded text', (tester) async {
    final session = ScanSession(mode: ScanMode.document, recognizedText: 'Seeded OCR output');
    await tester.pumpWidget(_wrap(RecognizedTextScreen(session: session)));
    await tester.pumpAndSettle();
    expect(find.text('Seeded OCR output'), findsOneWidget);
  });

  testWidgets('ContactDetailsScreen pre-fills fields', (tester) async {
    final session = ScanSession(
      mode: ScanMode.card,
      cardFields: {'name': 'Jane Doe', 'company': 'Acme', 'phone': '555-1234', 'email': 'jane@acme.com'},
    );
    await tester.pumpWidget(_wrap(ContactDetailsScreen(session: session)));
    await tester.pumpAndSettle();
    expect(find.text('Jane Doe'), findsOneWidget);
    expect(find.text('Acme'), findsOneWidget);
  });

  testWidgets('ExportScreen renders export options', (tester) async {
    final session = ScanSession(mode: ScanMode.document, recognizedText: 'text');
    await tester.pumpWidget(_wrap(ExportScreen(session: session)));
    await tester.pumpAndSettle();
    expect(find.text('PDF (all pages combined)'), findsOneWidget);
    expect(find.text('JPEG / PNG (one file per page)'), findsOneWidget);
    expect(find.text('Word-compatible document (.rtf)'), findsOneWidget);
  });

  testWidgets('ScanDetailScreen renders a seeded card scan', (tester) async {
    await ScanRepository().saveScanSet(ScanSet(
      id: 'seed-card',
      name: 'Seeded Card',
      mode: ScanMode.card,
      createdAt: DateTime.now(),
      cardFields: const CardFields(name: 'Pat Lee', company: 'Lee Co', phone: '1', email: 'p@lee.co'),
    ));
    await tester.pumpWidget(_wrap(const ScanDetailScreen(scanSetId: 'seed-card')));
    await tester.pumpAndSettle();
    expect(find.text('Pat Lee'), findsOneWidget);
  });

  testWidgets('SettingsScreen renders theme options and guide', (tester) async {
    await tester.pumpWidget(_wrap(const SettingsScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Light'), findsOneWidget);
    expect(find.text('Dark'), findsOneWidget);
    expect(find.textContaining('Google'), findsWidgets);
  });
}
