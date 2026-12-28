import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/scan_set.dart';

/// Google's document scanner (see DocumentScanner.kt).
class DocumentScanner {
  static const _channel = MethodChannel('com.skeptonic.clearscan/document_scanner');
  static const _lastOkKey = 'scanner_last_ok';

  /// Opens the scanner and returns temporary picture paths, empty if the user
  /// backed out. Throws [PlatformException] with a readable message.
  Future<List<String>> scan({int pageLimit = 30}) async {
    final uris = await _channel.invokeListMethod<String>('scanDocument', {'pageLimit': pageLimit});
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_lastOkKey, DateTime.now().millisecondsSinceEpoch);
    return [for (final uri in uris ?? const <String>[]) Uri.parse(uri).toFilePath()];
  }

  /// When the scanner last opened successfully on this phone.
  Future<DateTime?> lastWorked() async {
    final ms = (await SharedPreferences.getInstance()).getInt(_lastOkKey);
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }
}

/// A folder the user picked through Android's own folder chooser.
class ExportFolder {
  static const _channel = MethodChannel('com.skeptonic.clearscan/folder_storage');
  static const _prefsKey = 'export_folder_uri';

  Future<String?> _uri() async => (await SharedPreferences.getInstance()).getString(_prefsKey);

  /// Null when nothing is chosen, or the folder has since been deleted.
  Future<String?> displayName() async {
    final uri = await _uri();
    return uri == null ? null : _channel.invokeMethod<String>('folderDisplayName', {'uri': uri});
  }

  /// Returns the chosen folder's name, or null if the user backed out.
  Future<String?> choose() async {
    final uri = await _channel.invokeMethod<String>('pickFolder');
    if (uri == null) return null;
    await (await SharedPreferences.getInstance()).setString(_prefsKey, uri);
    return displayName();
  }

  Future<void> clear() async => (await SharedPreferences.getInstance()).remove(_prefsKey);

  /// Never replaces an existing file: Android adds "(1)" to the name instead.
  Future<void> write({required String sourcePath, required String fileName, required String mimeType}) async {
    await _channel.invokeMethod<void>('writeFile', {
      'treeUri': await _uri(),
      'sourcePath': sourcePath,
      'fileName': fileName,
      'mimeType': mimeType,
    });
  }
}

class Contacts {
  static const _channel = MethodChannel('com.skeptonic.clearscan/contacts');

  /// Opens the phone's own "new contact" form, pre-filled. The user decides
  /// there whether to save, so no contacts permission is needed.
  Future<void> add(CardFields fields) => _channel.invokeMethod<void>('add', fields.toMap());
}

/// The bundled cursive-handwriting model (see HandwritingRecognizer.kt).
class HandwritingModel {
  static const _channel = MethodChannel('com.skeptonic.clearscan/handwriting');

  Future<String> recognizeLine(String imagePath, Rect box) async =>
      await _channel.invokeMethod<String>('recognizeLine', {
        'path': imagePath,
        'left': box.left.round(),
        'top': box.top.round(),
        'right': box.right.round(),
        'bottom': box.bottom.round(),
      }) ??
      '';

  /// Frees the model's memory.
  Future<void> release() => _channel.invokeMethod<void>('release');
}
