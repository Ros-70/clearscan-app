import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Offset;

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import 'image_filters.dart';
import 'native.dart';

/// Owns the page image files in the app's private, permanent storage.
///
/// Each page is `<id>.jpg`. Once edited, the untouched picture is kept beside
/// it as `<id>.orig.jpg`, with the edit settings in `<id>.edit.json`. Pages from
/// the scanner also keep the photo they were cut from, as `<id>.photo.jpg`, with
/// the corners in `<id>.crop.json`, so the crop can be redone later.
class PageStore {
  Future<Directory> _dir() async {
    final docs = await getApplicationDocumentsDirectory();
    return Directory(p.join(docs.path, 'pages')).create(recursive: true);
  }

  static File _original(String path) => File('${p.withoutExtension(path)}.orig.jpg');
  static File _editFile(String path) => File('${p.withoutExtension(path)}.edit.json');
  static File _photo(String path) => File('${p.withoutExtension(path)}.photo.jpg');
  static File _cropFile(String path) => File('${p.withoutExtension(path)}.crop.json');

  /// Copies pictures from wherever the scanner or camera left them (usually a
  /// cache folder Android may empty at any time) into permanent storage.
  Future<List<String>> import(List<CapturedPage> pages) async {
    final dir = await _dir();
    final result = <String>[];
    for (final page in pages) {
      final bytes = await normalizeOrientation(await File(page.path).readAsBytes());
      final dest = p.join(dir.path, '${const Uuid().v4()}.jpg');
      if (page.photo != null) await _keepPhoto(dest, page);
      await _writeAtomically(File(dest), bytes);
      result.add(dest);
    }
    return result;
  }

  /// Removes the temporary copies once [pages] are safely stored.
  Future<void> discardTemporary(List<CapturedPage> pages) async {
    for (final page in pages) {
      if (await owns(page.path) || (page.photo != null && await owns(page.photo!))) continue;
      try {
        await page.deleteFiles();
      } catch (_) {
        // The start-up sweep will get it.
      }
    }
  }

  Future<void> _keepPhoto(String path, CapturedPage page) async {
    if (page.photo != _photo(path).path) await _writeAtomically(_photo(path), await File(page.photo!).readAsBytes());
    await _cropFile(path).writeAsString(jsonEncode([
      for (final c in page.corners ?? const <Offset>[]) ...[c.dx, c.dy],
    ]));
  }

  /// The photo behind a scanned page, for cropping it again. Null for others.
  Future<CapturedPage?> cropOf(String path) async {
    if (!await _photo(path).exists()) return null;
    List<Offset>? corners;
    try {
      final v = (jsonDecode(await _cropFile(path).readAsString()) as List).cast<num>();
      if (v.length == 8) corners = [for (var i = 0; i < 8; i += 2) Offset(v[i].toDouble(), v[i + 1].toDouble())];
    } catch (_) {
      // Start again from the whole photo.
    }
    return CapturedPage(path, photo: _photo(path).path, corners: corners);
  }

  /// Replaces a page's picture with a new crop, keeping its other edits.
  Future<void> recrop(String path, CapturedPage crop) async {
    final edit = await editOf(path);
    await _keepPhoto(path, crop);
    await _writeAtomically(File(path), await File(crop.path).readAsBytes());
    for (final file in [_original(path), _editFile(path)]) {
      if (await file.exists()) await file.delete();
    }
    if (!edit.isIdentity) await applyEdit(path, edit);
    if (!await owns(crop.path)) await File(crop.path).delete();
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
      for (final file in [File(path), _original(path), _editFile(path), _photo(path), _cropFile(path)]) {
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
    // Photos and exports left in the cache, for example by a crash.
    await for (final entry in (await getTemporaryDirectory()).list(recursive: true)) {
      if (entry is! File || !_leftovers.hasMatch(entry.path) || await owns(entry.path)) continue;
      if ((await entry.lastModified()).isBefore(cutoff)) await entry.delete();
    }
  }

  static final _leftovers = RegExp(r'\.(jpg|pdf|rtf)$');

  static Future<void> _writeAtomically(File file, List<int> bytes) async {
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(file.path);
  }
}
