import 'package:flowly/features/player/draggable_player.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a swipe on the mini player picks the direction', () {
    expect(miniSwipeStep(-100, 0), 1);
    expect(miniSwipeStep(100, 0), -1);
    expect(miniSwipeStep(-20, -900), 1);
    expect(miniSwipeStep(20, 0), 0);
  });
}
