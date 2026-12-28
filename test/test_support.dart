import 'dart:io';

import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class FakePathProviderPlatform extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  final Directory baseDir;
  FakePathProviderPlatform(this.baseDir);

  @override
  Future<String?> getApplicationDocumentsPath() async => baseDir.path;

  @override
  Future<String?> getTemporaryPath() async => baseDir.path;
}

/// Configures sqflite (via FFI, so no native plugin channel is needed),
/// path_provider, and shared_preferences with in-memory/temp-dir fakes so
/// widget and repository tests can run in plain `flutter test` / CI without
/// a device or emulator.
Directory setUpTestEnvironment() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  final tempDir = Directory.systemTemp.createTempSync('clearscan_test_');
  PathProviderPlatform.instance = FakePathProviderPlatform(tempDir);

  SharedPreferences.setMockInitialValues({});

  return tempDir;
}

String writeJpeg(Directory dir, String name, {int width = 60, int height = 80, int gray = 200}) {
  final image = img.Image(width: width, height: height)..clear(img.ColorRgb8(gray, gray, gray));
  final file = File(p.join(dir.path, name))..writeAsBytesSync(img.encodeJpg(image));
  return file.path;
}

/// Flutter tests normally draw every letter as a wide box; the real Android
/// fonts make layout checks meaningful.
Future<void> loadRealFonts() async {
  final dir = p.join(Platform.environment['FLUTTER_ROOT']!, 'bin/cache/artifacts/material_fonts');
  ByteData read(String name) => ByteData.sublistView(File(p.join(dir, name)).readAsBytesSync());
  final roboto = FontLoader('Roboto');
  for (final weight in ['Regular', 'Medium', 'Bold']) {
    roboto.addFont(Future.value(read('Roboto-$weight.ttf')));
  }
  await roboto.load();
  await (FontLoader('MaterialIcons')..addFont(Future.value(read('MaterialIcons-Regular.otf')))).load();
}
