import 'dart:io';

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
