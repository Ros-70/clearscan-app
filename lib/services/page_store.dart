import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import 'image_filters.dart';

/// Owns the page image files in the app's private, permanent storage.
///
/// Each page is `<id>.jpg`. Once edited, the untouched picture is kept beside
/// it as `<id>.orig.jpg`, with the edit settings in `<id>.edit.json`.
class PageStore {
  Future<Directory> _dir() async {
    final docs = await getApplicationDocumentsDirectory();
    return Directory(p.join(docs.path, 'pages')).create(recursive: true);
  }

  static File _original(String path) => File('${p.withoutExtension(path)}.orig.jpg');
  static File _editFile(String path) => File('${p.withoutExtension(path)}.edit.json');

  /// Copies pictures from wherever the scanner or camera left them (usually a
  /// cache folder Android may empty at any time) into permanent storage.
  Future<List<String>> import(List<String> sources) async {
    final dir = await _dir();
    final result = <String>[];
    for (final source in sources) {
      final bytes = await normalizeOrientation(await File(source).readAsBytes());
      final dest = p.join(dir.path, '${const Uuid().v4()}.jpg');
      await _writeAtomically(File(dest), bytes);
      result.add(dest);
    }
    return result;
  }

  File originalOf(String path) {
    final original = _original(path);
    return original.existsSync() ? original : File(path);
  }

  Future<PageEdit> editOf(String path) async {
    try {
      final json = jsonDecode(await _editFile(path).readAsString());
      return PageEdit.fromJson((json as Map).cast<String, Object?>());
    } catch (_) {
      return const PageEdit();
    }
  }

  Future<void> applyEdit(String path, PageEdit edit) async {
    final original = _original(path);
    if (edit.isIdentity) {
      if (await original.exists()) await original.rename(path);
      if (await _editFile(path).exists()) await _editFile(path).delete();
      return;
    }
    final source = await originalOf(path).readAsBytes();
    final rendered = await renderEdit(source, edit);
    if (rendered == null) throw const FileSystemException('This picture could not be read');
    if (!await original.exists()) await _writeAtomically(original, source);
    await _writeAtomically(File(path), rendered);
    await _editFile(path).writeAsString(jsonEncode(edit.toJson()));
  }

  Future<void> delete(Iterable<String> paths) async {
    for (final path in paths) {
      for (final file in [File(path), _original(path), _editFile(path)]) {
        try {
          if (await file.exists()) await file.delete();
        } on FileSystemException {
          // The sweep will pick it up later.
        }
      }
    }
  }

  Future<bool> owns(String path) async => p.isWithin((await _dir()).path, path);

  /// Removes files no scan refers to, e.g. after a crash mid-import. Recent
  /// files are left alone because a scan in progress may be about to use them.
  Future<void> sweep(Set<String> referenced) async {
    final keep = referenced.map((r) => p.basenameWithoutExtension(r)).toSet();
    final cutoff = DateTime.now().subtract(const Duration(days: 1));
    await for (final entry in (await _dir()).list()) {
      if (entry is! File) continue;
      if (keep.contains(p.basename(entry.path).split('.').first)) continue;
      if ((await entry.lastModified()).isAfter(cutoff)) continue;
      await entry.delete();
    }
  }

  static Future<void> _writeAtomically(File file, List<int> bytes) async {
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(file.path);
  }
}
