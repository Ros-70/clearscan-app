import 'package:clearscan/services/ocr_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// Stands in for the phone's handwriting reader: each page has these lines.
  List<String> simulate(Map<String, List<String>> pages, {bool broken = false}) {
    final calls = <String>[];
    var open = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('com.skeptonic.clearscan/handwriting'), (call) async {
      calls.add(call.method);
      switch (call.method) {
        case 'open':
          open = pages[(call.arguments as Map)['path']]!;
          return open.length;
        case 'readLine':
          if (broken) throw PlatformException(code: 'ERROR');
          return open[(call.arguments as Map)['index'] as int];
      }
      return null;
    });
    return calls;
  }

  test('reads handwriting line by line, page by page, then frees the memory', () async {
    final calls = simulate({
      'a': ['Dear Sam,', '', 'see you soon'],
      'b': [],
      'c': ['Second page'],
    });
    final progress = <double>[];
    final text = await OcrService().recognize(['a', 'b', 'c'], OcrEngine.handwriting, onProgress: progress.add);
    expect(text, 'Dear Sam,\nsee you soon\n\nSecond page');
    expect(progress, [...progress]..sort());
    expect(progress.last, 1);
    expect(calls.last, 'release');
  });

  test('frees the memory even if reading fails', () async {
    final calls = simulate({'a': ['x']}, broken: true);
    await expectLater(OcrService().recognize(['a'], OcrEngine.handwriting), throwsA(isA<PlatformException>()));
    expect(calls.last, 'release');
  });
}
