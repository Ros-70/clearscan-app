import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/scan_set.dart';
import 'auto_shutter.dart';

/// A page straight from a camera or the gallery, as temporary files.
class CapturedPage {
  /// The picture to keep: the flattened page, or the whole photo.
  final String path;

  /// The full photo the page was cut from, and where its corners were (0..1,
  /// clockwise from top left). Null for plain photos.
  final String? photo;
  final List<Offset>? corners;

  /// How sure the scanner was about the edges, 0..1.
  final double confidence;

  const CapturedPage(this.path, {this.photo, this.corners, this.confidence = 1});

  /// For a page that won't be kept, or has been stored elsewhere.
  Future<void> deleteFiles() async {
    for (final path in {path, if (photo != null) photo!}) {
      final file = File(path);
      if (await file.exists()) await file.delete();
    }
  }
}

/// The live picture (a texture, needing [quarterTurns] to be upright) and what
/// the scanner's camera can do.
typedef CameraAbilities = ({int texture, int quarterTurns, bool hasFlash, double minExposure, double maxExposure});

/// The document scanner's camera (see ScannerCamera.kt).
class ScannerCamera {
  static const _channel = MethodChannel('com.skeptonic.clearscan/scanner');
  static const _events = EventChannel('com.skeptonic.clearscan/scanner_events');

  Future<bool> hasPermission() async => await _channel.invokeMethod<bool>('hasPermission') ?? false;
  Future<bool> requestPermission() async => await _channel.invokeMethod<bool>('requestPermission') ?? false;

  Future<CameraAbilities> start() async {
    final info = (await _channel.invokeMapMethod<String, Object?>('start'))!;
    return (
      texture: info['texture']! as int,
      quarterTurns: info['quarterTurns']! as int,
      hasFlash: info['hasFlash']! as bool,
      minExposure: info['minExposure']! as double,
      maxExposure: info['maxExposure']! as double,
    );
  }

  Future<void> stop() => _channel.invokeMethod<void>('stop');

  /// Where the page is, several times a second.
  Stream<PageSighting> get sightings => _events.receiveBroadcastStream().map((event) {
        final map = event as Map;
        if (map['error'] != null) throw PlatformException(code: 'FINDER', message: map['error'] as String);
        return PageSighting(
          corners: _toCorners(map['corners']),
          confidence: map['confidence'] as double,
          time: map['time'] as int,
        );
      });

  Future<String> capture() async => (await _channel.invokeMethod<String>('capture'))!;
  Future<void> setFlash(String mode) => _channel.invokeMethod<void>('setFlash', mode);
  Future<void> setExposure(double ev) => _channel.invokeMethod<void>('setExposure', ev);

  /// Focuses on a point, 0..1 across the picture.
  Future<void> focus(Offset at) => _channel.invokeMethod<void>('focus', {'x': at.dx, 'y': at.dy});
}

List<Offset>? _toCorners(Object? value) {
  if (value == null) return null;
  final v = (value as List).cast<double>();
  return [for (var i = 0; i < 8; i += 2) Offset(v[i], v[i + 1])];
}

/// Finds, flattens and crops pages in photos, entirely on the phone.
class PageScanner {
  static const _channel = MethodChannel('com.skeptonic.clearscan/pages');

  Future<CapturedPage> scan(String photo) async {
    final r = (await _channel.invokeMapMethod<String, Object?>('scan', {'photo': photo}))!;
    return CapturedPage(
      r['page']! as String,
      photo: r['photo'] as String?,
      corners: _toCorners(r['corners']),
      confidence: r['confidence']! as double,
    );
  }

  /// Where the page is in a photo, or null if there is no clear page.
  Future<List<Offset>?> findEdges(String photo) async =>
      _toCorners(await _channel.invokeMethod<Object>('findEdges', {'photo': photo}));

  /// Cuts the page out again with corners chosen by hand.
  Future<String> crop(String photo, List<Offset> corners) async => (await _channel.invokeMethod<String>('crop', {
        'photo': photo,
        'corners': Float64List.fromList([for (final c in corners) ...[c.dx, c.dy]]),
      }))!;

  /// Pictures picked in Android's own file chooser, copied to temporary files.
  Future<List<String>> pickImages() async => await _channel.invokeListMethod<String>('pickImages') ?? const [];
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

/// The bundled handwriting reader (see HandwritingReader.kt).
class HandwritingModel {
  static const _channel = MethodChannel('com.skeptonic.clearscan/handwriting');

  /// Finds the lines of writing on a page. Returns how many there are.
  Future<int> open(String imagePath) async => (await _channel.invokeMethod<int>('open', {'path': imagePath}))!;

  /// Reads one line of the open page.
  Future<String> readLine(int index) async => (await _channel.invokeMethod<String>('readLine', {'index': index}))!;

  /// Frees the model's memory.
  Future<void> release() => _channel.invokeMethod<void>('release');
}
