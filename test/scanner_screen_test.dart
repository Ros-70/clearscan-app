import 'dart:async';
import 'dart:typed_data';

import 'package:clearscan/screens/crop_screen.dart';
import 'package:clearscan/screens/scanner_screen.dart';
import 'package:clearscan/services/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

/// Stands in for ScannerCamera.kt and PageScanner.kt.
class FakeScanner {
  final calls = <String>[];
  bool allowed = true;
  bool stalled = false;
  bool unreadable = false;
  double confidence = 0.9;
  int photos = 0;
  late final String picture;
  MockStreamHandlerEventSink? events;
  int time = 0;

  void install(WidgetTester tester, String picture) {
    this.picture = picture;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(const MethodChannel('com.skeptonic.clearscan/scanner'), (call) async {
      calls.add(call.arguments == null ? call.method : '${call.method} ${call.arguments}');
      return switch (call.method) {
        'requestPermission' || 'hasPermission' => allowed,
        'start' => {'texture': 1, 'quarterTurns': 1, 'hasFlash': true, 'minExposure': -2.0, 'maxExposure': 2.0},
        'capture' => stalled ? await Completer<String>().future : '/photo${++photos}.jpg',
        _ => null,
      };
    });
    messenger.setMockMethodCallHandler(const MethodChannel('com.skeptonic.clearscan/pages'), (call) async {
      calls.add(call.method);
      if (unreadable && call.method == 'scan') throw PlatformException(code: 'FAILED');
      if (call.method == 'pickImages') return ['/a.jpg', '/b.jpg'];
      if (call.method == 'crop') return picture;
      return {'photo': picture, 'page': picture, 'corners': _corners(0.1), 'confidence': confidence};
    });
    messenger.setMockStreamHandler(
      const EventChannel('com.skeptonic.clearscan/scanner_events'),
      MockStreamHandler.inline(onListen: (_, sink) {
        events = sink;
      }),
    );
  }

  static Float64List _corners(double m) => Float64List.fromList([m, m, 1 - m, m, 1 - m, 1 - m, m, 1 - m]);

  Future<void> frames(WidgetTester tester, int count, {bool page = true, double margin = 0.1}) async {
    for (var i = 0; i < count; i++) {
      time += 100;
      events!.success({'corners': page ? _corners(margin) : null, 'confidence': page ? 0.9 : 0.0, 'time': time});
      await tester.pump(const Duration(milliseconds: 100));
    }
  }
}

void main() {
  setUpAll(loadRealFonts);
  final temp = setUpTestEnvironment();
  late FakeScanner scanner;
  late List<CapturedPage>? result;

  Future<void> open(WidgetTester tester, {void Function(FakeScanner)? prepare}) async {
    tester.view
      ..physicalSize = const Size(1440, 3168)
      ..devicePixelRatio = 3.5
      ..padding = const FakeViewPadding(top: 120, bottom: 160)
      ..viewPadding = const FakeViewPadding(top: 120, bottom: 160);
    addTearDown(tester.view.reset);
    scanner = FakeScanner();
    prepare?.call(scanner);
    scanner.install(tester, writeJpeg(temp, 'page.jpg', width: 300, height: 400));
    result = null;
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          child: const Text('go'),
          onPressed: () async => result = await Navigator.push(
              context, MaterialPageRoute<List<CapturedPage>>(builder: (_) => const ScannerScreen())),
        ),
      ),
    ));
    await tester.tap(find.text('go'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  testWidgets('scans several pages hands-free', (tester) async {
    await open(tester);
    expect(find.text('Point the camera at a page'), findsOneWidget);
    await scanner.frames(tester, 12);
    expect(scanner.photos, 1);
    expect(find.textContaining('Got it'), findsOneWidget);
    await scanner.frames(tester, 6, page: false);
    await scanner.frames(tester, 12);
    expect(scanner.photos, 2);
    await tester.tap(find.text('Done (2)'));
    await tester.pumpAndSettle();
    expect(result, hasLength(2));
    expect(result!.first.photo, isNotNull);
    expect(result!.first.corners, hasLength(4));
  });

  testWidgets('undo drops the last page and lets it be scanned again', (tester) async {
    await open(tester);
    await scanner.frames(tester, 12);
    await tester.tap(find.text('Undo'));
    await tester.pump();
    expect(find.text('Done'), findsOneWidget);
    await scanner.frames(tester, 12);
    expect(scanner.photos, 2);
  });

  testWidgets('with Auto off, only the button takes photos, and the choice is remembered', (tester) async {
    await open(tester);
    await tester.tap(find.byType(Switch));
    await scanner.frames(tester, 20);
    expect(scanner.photos, 0);
    expect(find.text('Tap to scan'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Take photo'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(scanner.photos, 1);
    await open(tester);
    expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
    await tester.tap(find.byType(Switch));
    await tester.pump();
  });

  testWidgets('a page with unclear edges is shown for checking before saving', (tester) async {
    await open(tester, prepare: (s) => s.confidence = 0.2);
    await scanner.frames(tester, 12);
    await tester.tap(find.text('Done (1)'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 2)).catchError((_) => 0);
    expect(find.text('Check page 1'), findsOneWidget);
    expect(find.byType(CropScreen), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(result, hasLength(1)); // backing out keeps the page as found
  });

  testWidgets('pictures from the phone go through the same steps', (tester) async {
    await open(tester);
    await tester.tap(find.byTooltip('Use pictures from this phone'));
    await tester.pumpAndSettle();
    expect(result, hasLength(2));
    expect(scanner.photos, 0);
  });

  testWidgets('flash and exposure reach the camera', (tester) async {
    await open(tester);
    await tester.tap(find.text('Torch'));
    await tester.drag(find.byType(Slider), const Offset(60, 0));
    await tester.pump();
    expect(scanner.calls, contains('setFlash torch'));
    expect(scanner.calls.last, startsWith('setExposure'));
  });

  testWidgets('if nothing could be read, the camera comes back', (tester) async {
    await open(tester, prepare: (s) => s.unreadable = true);
    await scanner.frames(tester, 12);
    await tester.tap(find.text('Done (1)'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.textContaining('couldn\'t be read'), findsOneWidget);
    expect(scanner.calls, containsAllInOrder(['start', 'stop', 'start']));
    expect(find.text('Point the camera at a page'), findsOneWidget);
    expect(result, isNull);
  });

  testWidgets('a stalled camera is restarted', (tester) async {
    await open(tester, prepare: (s) => s.stalled = true);
    await tester.tap(find.text('Torch'));
    await scanner.frames(tester, 12);
    scanner.stalled = false;
    await tester.pump(const Duration(seconds: 13));
    await tester.pump();
    expect(find.textContaining('was restarted'), findsOneWidget);
    expect(scanner.calls.where((c) => c == 'start'), hasLength(2));
    expect(scanner.calls.where((c) => c == 'setFlash torch'), hasLength(2));
    await scanner.frames(tester, 12);
    expect(scanner.photos, 1);
  });

  testWidgets('without camera permission it says what to do', (tester) async {
    await open(tester, prepare: (s) => s.allowed = false);
    expect(find.textContaining('needs permission'), findsOneWidget);
    void comeBack() => [AppLifecycleState.inactive, AppLifecycleState.resumed]
        .forEach(tester.binding.handleAppLifecycleStateChanged);
    comeBack();
    await tester.pump();
    expect(scanner.calls.where((c) => c == 'requestPermission'), hasLength(1)); // no nagging
    scanner.allowed = true; // granted in Android's settings
    comeBack();
    await tester.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 3));
    expect(find.text('Point the camera at a page'), findsOneWidget);
  });

  testWidgets('closing asks before discarding pages', (tester) async {
    await open(tester);
    await scanner.frames(tester, 12);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Discard pages?'), findsOneWidget);
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(result, isEmpty);
  });
}
