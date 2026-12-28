import 'package:clearscan/services/auto_shutter.dart';
import 'package:flutter_test/flutter_test.dart';

List<Offset> page({double left = 0.15, double top = 0.15, double size = 0.7}) => [
      Offset(left, top),
      Offset(left + size, top),
      Offset(left + size, top + size),
      Offset(left, top + size),
    ];

void main() {
  late AutoShutter shutter;
  late int now;
  setUp(() {
    shutter = AutoShutter();
    now = 0;
  });

  /// Feeds [count] frames 100 ms apart; true if any of them took the photo.
  bool feed(int count, List<Offset>? corners, {double confidence = 0.9}) {
    for (var i = 0; i < count; i++) {
      now += 100;
      if (shutter.update(PageSighting(corners: corners, confidence: confidence, time: now))) {
        shutter.taken(corners, now);
        return true;
      }
    }
    return false;
  }

  test('shoots once the page has been still for a moment, not before', () {
    expect(feed(7, page()), isFalse);
    expect(shutter.hint, ScanHint.hold);
    expect(shutter.progress, greaterThan(0.5));
    expect(feed(2, page()), isTrue);
  });

  test('movement starts the wait again', () {
    feed(6, page());
    expect(feed(6, page(left: 0.2)), isFalse);
    expect(feed(3, page(left: 0.2)), isTrue);
  });

  test('the same page is not scanned twice, but the next one is', () {
    expect(feed(20, page()), isTrue);
    expect(feed(60, page(left: 0.16)), isFalse);
    expect(shutter.hint, ScanHint.next);
    feed(5, null); // page lifted away
    expect(feed(20, page()), isTrue);
  });

  test('a page slid into a clearly different place counts as new', () {
    feed(20, page());
    feed(12, page()); // still there for a while
    expect(feed(20, page(left: 0.28)), isTrue);
  });

  test('a flicker does not count as the page going away', () {
    feed(20, page());
    feed(2, null);
    expect(feed(30, page()), isFalse);
  });

  test('explains what is wrong instead of shooting', () {
    expect(feed(20, null), isFalse);
    expect(shutter.hint, ScanHint.searching);
    expect(feed(20, page(), confidence: 0.3), isFalse);
    expect(shutter.hint, ScanHint.searching);
    expect(feed(20, page(size: 0.3)), isFalse);
    expect(shutter.hint, ScanHint.closer);
    for (final confidence in [0.9, 0.5]) {
      expect(feed(20, page(left: 0.006, size: 0.8), confidence: confidence), isFalse);
      expect(shutter.hint, ScanHint.wholePage);
    }
  });

  test('a tilted page whose first corner flips between frames is still steady', () {
    final p = page();
    var shot = false;
    for (var i = 0; i < 12 && !shot; i++) {
      shot = feed(1, i.isEven ? p : [...p.skip(1), p.first]);
    }
    expect(shot, isTrue);
  });

  test('manual mode never shoots by itself', () {
    shutter.automatic = false;
    expect(feed(50, page()), isFalse);
    expect(shutter.hint, ScanHint.ready);
  });
}
