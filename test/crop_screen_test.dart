import 'dart:typed_data';

import 'package:clearscan/screens/crop_screen.dart';
import 'package:clearscan/services/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

void main() {
  final temp = setUpTestEnvironment();

  const drawn = [Offset(0.1, 0.1), Offset(0.9, 0.1), Offset(0.9, 0.9), Offset(0.1, 0.9)];
  MethodCall? sent;
  List<double>? edges;
  CapturedPage? result;
  late String photo;

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> open(WidgetTester tester) async {
    edges = null;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('com.skeptonic.clearscan/pages'),
        (call) async {
      if (call.method == 'findEdges') return edges == null ? null : Float64List.fromList(edges!);
      sent = call;
      return '/cut.jpg';
    });
    photo = writeJpeg(temp, 'photo.jpg', width: 300, height: 400);
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          child: const Text('go'),
          onPressed: () async => result = await Navigator.push(
              context,
              MaterialPageRoute<CapturedPage>(
                builder: (_) => CropScreen(page: CapturedPage('/page.jpg', photo: photo, corners: drawn)),
              )),
        ),
      ),
    ));
    await tester.tap(find.text('go'));
    await settle(tester);
  }

  Future<List<double>> applied(WidgetTester tester) async {
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    return (sent!.arguments as Map)['corners'] as List<double>;
  }

  testWidgets('dragging a corner changes the crop; a crossed outline can\'t be applied', (tester) async {
    await open(tester);
    final picture = tester.getRect(find.byWidgetPredicate((w) => w is GestureDetector && w.child is CustomPaint));
    Offset at(double x, double y) => picture.topLeft + Offset(x * picture.width, y * picture.height);

    Future<void> drag(Offset from, Offset to) async {
      final finger = await tester.startGesture(from);
      await finger.moveTo(Offset.lerp(from, to, 0.5)!);
      await finger.moveTo(to);
      await finger.up();
      await tester.pump();
    }

    FilledButton apply() => tester.widget(find.widgetWithText(FilledButton, 'Apply'));
    await drag(at(0.1, 0.1), at(0.95, 0.95));
    expect(apply().onPressed, isNull);
    await drag(at(0.95, 0.95), at(0.3, 0.2));
    expect(apply().onPressed, isNotNull);

    final corners = await applied(tester);
    expect(corners[0], closeTo(0.3, 0.08));
    expect(corners[1], closeTo(0.2, 0.08));
    expect(corners.sublist(2), [0.9, 0.1, 0.9, 0.9, 0.1, 0.9]);
    expect(result!.path, '/cut.jpg');
    expect(result!.photo, photo);
  });

  testWidgets('the edges ClearScan finds can be brought back after choosing the whole photo', (tester) async {
    await open(tester);
    edges = [0.2, 0.2, 0.8, 0.2, 0.8, 0.8, 0.2, 0.8];
    await tester.tap(find.text('Whole photo'));
    await tester.pump();
    await tester.tap(find.text('Page edges'));
    await settle(tester);
    expect(await applied(tester), edges);
  });

  testWidgets('without clear edges the outline stays as it was', (tester) async {
    await open(tester);
    await tester.tap(find.text('Page edges'));
    await settle(tester);
    expect(find.textContaining('No clear edges'), findsOneWidget);
    expect(await applied(tester), [0.1, 0.1, 0.9, 0.1, 0.9, 0.9, 0.1, 0.9]);
  });
}
