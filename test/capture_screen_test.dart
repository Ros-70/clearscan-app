import 'dart:async';
import 'dart:math';

import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:clearscan/screens/capture_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import 'test_support.dart';

class FakeCamera extends CameraPlatform with MockPlatformInterfaceMixin {
  final bool hasExposure;
  FakeCamera({this.hasExposure = true});
  final calls = <String>[];

  @override
  Future<List<CameraDescription>> availableCameras() async => const [
        CameraDescription(name: 'back', lensDirection: CameraLensDirection.back, sensorOrientation: 90),
      ];
  @override
  Future<int> createCameraWithSettings(CameraDescription d, MediaSettings s) async => 1;
  @override
  Future<int> createCamera(CameraDescription d, ResolutionPreset? r, {bool enableAudio = false}) async => 1;
  @override
  Stream<CameraInitializedEvent> onCameraInitialized(int id) => Stream.value(
      const CameraInitializedEvent(1, 1600, 1200, ExposureMode.auto, true, FocusMode.auto, true));
  @override
  Future<void> initializeCamera(int id, {ImageFormatGroup imageFormatGroup = ImageFormatGroup.unknown}) async {}
  @override
  Stream<DeviceOrientationChangedEvent> onDeviceOrientationChanged() => const Stream.empty();
  @override
  Stream<CameraErrorEvent> onCameraError(int id) => const Stream.empty();
  @override
  Stream<CameraClosingEvent> onCameraClosing(int id) => const Stream.empty();
  @override
  Widget buildPreview(int id) => const ColoredBox(color: Colors.blueGrey);
  @override
  Future<double> getMinExposureOffset(int id) async =>
      hasExposure ? -4 : throw PlatformException(code: 'unsupported');
  @override
  Future<double> getMaxExposureOffset(int id) async => 4;
  @override
  Future<double> getExposureOffsetStepSize(int id) async => 0.1;
  @override
  Future<double> getMinZoomLevel(int id) async => 1;
  @override
  Future<double> getMaxZoomLevel(int id) async => 20;
  @override
  Future<double> setExposureOffset(int id, double o) async {
    calls.add('exposure ${o.sign}');
    return o;
  }

  @override
  Future<void> setFlashMode(int id, FlashMode m) async => calls.add('flash ${m.name}');
  @override
  Future<void> setZoomLevel(int id, double z) async => calls.add('zoom');
  @override
  Future<void> setFocusPoint(int id, Point<double>? p) async =>
      calls.add('focus ${p!.x.toStringAsFixed(1)},${p.y.toStringAsFixed(1)}');
  @override
  Future<void> setExposurePoint(int id, Point<double>? p) async {}
  @override
  Future<XFile> takePicture(int id) async => XFile('/shot${calls.length}.jpg');
  @override
  Future<void> dispose(int id) async => calls.add('dispose');
}

void main() {
  setUpAll(loadRealFonts);

  Future<FakeCamera> open(WidgetTester tester, {bool hasExposure = true, void Function(List<String>?)? onResult}) async {
    // A OnePlus 12 sized screen: 1440x3168 at 3.5x.
    tester.view
      ..physicalSize = const Size(1440, 3168)
      ..devicePixelRatio = 3.5
      ..padding = const FakeViewPadding(top: 120, bottom: 160)
      ..viewPadding = const FakeViewPadding(top: 120, bottom: 160);
    addTearDown(tester.view.reset);
    final camera = FakeCamera(hasExposure: hasExposure);
    CameraPlatform.instance = camera;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          child: const Text('go'),
          onPressed: () async {
            final shots = await Navigator.push(
                context, MaterialPageRoute<List<String>>(builder: (_) => const CaptureScreen()));
            onResult?.call(shots);
          },
        ),
      ),
    ));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    return camera;
  }

  testWidgets('flash, exposure, zoom and shutter are all visible and clear of the navigation bar', (tester) async {
    await open(tester);
    final bottom = (3168 - 160) / 3.5;
    for (final f in [
      find.text('Off'), find.text('Auto'), find.text('On'), find.text('Torch'), //
      find.text('Exposure'), find.text('Zoom'), find.text('Done'),
    ]) {
      expect(f.hitTestable(), findsOneWidget);
      expect(tester.getBottomLeft(f).dy, lessThan(bottom));
    }
    expect(find.byType(Slider).hitTestable(), findsNWidgets(2));
  });

  testWidgets('the controls reach the camera', (tester) async {
    final camera = await open(tester);
    await tester.tap(find.text('Torch'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(Slider).first, const Offset(80, 0));
    await tester.pumpAndSettle();
    expect(camera.calls, containsAll(['flash torch', 'exposure 1.0']));
    expect(find.textContaining('+'), findsOneWidget);
  });

  testWidgets('tapping the picture focuses there', (tester) async {
    final camera = await open(tester);
    await tester.tapAt(tester.getCenter(find.byType(ColoredBox).last));
    await tester.pump(const Duration(seconds: 2));
    expect(camera.calls.where((c) => c.startsWith('focus')), isNotEmpty);
  });

  testWidgets('an unsupported control is shown as unavailable; the rest still work', (tester) async {
    await open(tester, hasExposure: false);
    expect(find.text('n/a'), findsOneWidget);
    expect(find.text('Torch').hitTestable(), findsOneWidget);
    expect(tester.widget<Slider>(find.byType(Slider).last).onChanged, isNotNull);
  });

  testWidgets('several shots can be taken, and closing asks before discarding them', (tester) async {
    List<String>? result;
    await open(tester, onResult: (r) => result = r);
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.bySemanticsLabel('Take photo'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Discard photos?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done (2)'));
    await tester.pumpAndSettle();
    expect(result, hasLength(2));
  });

  testWidgets('the camera is released in the background and reopened on return', (tester) async {
    final camera = await open(tester);
    for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await tester.pump();
    expect(camera.calls, contains('dispose'));
    for (final s in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await tester.pumpAndSettle();
    expect(find.text('Torch').hitTestable(), findsOneWidget);
  });
}
