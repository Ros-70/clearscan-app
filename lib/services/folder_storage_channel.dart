import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Dart side of the hand-written platform channel in MainActivity.kt that
/// lets the user pick (or create) a folder anywhere on their phone via
/// Android's Storage Access Framework, and write exported files into it.
/// The chosen folder's URI is remembered in SharedPreferences so it only
/// needs picking once. See DECISIONS.md.
class FolderStorageChannel {
  static const _channel = MethodChannel('com.skeptonic.clearscan/folder_storage');
  static const _prefsKey = 'export_folder_uri';

  Future<String?> getSavedFolderUri() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_prefsKey);
  }

  Future<String?> getSavedFolderDisplayName() async {
    final uri = await getSavedFolderUri();
    if (uri == null) return null;
    return _channel.invokeMethod<String>('folderDisplayName', {'uri': uri});
  }

  /// Opens the system folder picker and remembers the choice. Returns the
  /// chosen folder's display name, or null if the user cancelled.
  Future<String?> pickAndSaveFolder() async {
    final uri = await _channel.invokeMethod<String>('pickFolder');
    if (uri == null) return null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKey, uri);
    return _channel.invokeMethod<String>('folderDisplayName', {'uri': uri});
  }

  Future<void> clearSavedFolder() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefsKey);
  }

  /// Copies the local file at [sourcePath] into the saved folder as
  /// [fileName]. Returns false (without throwing) if no folder is saved or
  /// the write fails — callers treat this as "best effort, local copy is
  /// still safe in the app's own storage".
  Future<bool> writeToSavedFolder({
    required String sourcePath,
    required String fileName,
    required String mimeType,
  }) async {
    final uri = await getSavedFolderUri();
    if (uri == null) return false;
    final ok = await _channel.invokeMethod<bool>('writeFile', {
      'treeUri': uri,
      'fileName': fileName,
      'sourcePath': sourcePath,
      'mimeType': mimeType,
    });
    return ok ?? false;
  }
}
