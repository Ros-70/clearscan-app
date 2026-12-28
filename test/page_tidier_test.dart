import 'package:clearscan/services/page_tidier.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  List<({double angle, int letters})> lines(double angle, {int count = 5}) =>
      [for (var i = 0; i < count; i++) (angle: angle + i - 2, letters: 20)];

  test('turns a page so its text reads upright', () {
    expect(quarterTurnsToUpright(lines(0)), 0);
    expect(quarterTurnsToUpright(lines(90)), 3);
    expect(quarterTurnsToUpright(lines(-90)), 1);
    expect(quarterTurnsToUpright(lines(178)), 2);
    expect(quarterTurnsToUpright(lines(-179)), 2);
  });
  test('leaves it alone when unsure', () {
    expect(quarterTurnsToUpright([]), 0);
    expect(quarterTurnsToUpright([(angle: 90, letters: 6)]), 0);
    expect(quarterTurnsToUpright([...lines(90), ...lines(0, count: 4)]), 0);
    expect(quarterTurnsToUpright([for (var i = 0; i < 30; i++) (angle: 90, letters: 2)]), 0);
  });
}
