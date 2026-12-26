import 'package:flowly/features/player/lyrics_fill.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const text = 'aaaa bbbb cccc dddd eeee ffff';

  LyricFill measure() {
    final painter = TextPainter(
      text: const TextSpan(
        text: text,
        style: TextStyle(fontSize: 20, height: 1.22),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 3,
    )..layout(maxWidth: 200);
    addTearDown(painter.dispose);
    return LyricFill.measure(painter, text);
  }

  test('each wrapped row is assigned to its own characters', () {
    final fill = measure();

    expect(fill.rowWidths.length, greaterThan(1));
    expect(fill.glyphs, hasLength(text.length));
    expect(
      fill.glyphs.map((glyph) => glyph.row).toSet(),
      {for (var row = 0; row < fill.rowWidths.length; row++) row},
    );
  });

  test('a row starts only after the previous one is completely filled', () {
    final fill = measure();

    for (var step = 0; step <= 1000; step++) {
      final values = [
        for (var i = 0; i < text.length; i++) fill.reveal(i, step / 1000),
      ];
      for (var i = 0; i < text.length; i++) {
        if (values[i] <= 0) continue;
        for (var j = 0; j < text.length; j++) {
          if (fill.glyphs[j].row < fill.glyphs[i].row) {
            expect(values[j], closeTo(1, 1e-9), reason: 'step $step');
          }
        }
      }
    }
  });

  test('nothing is lit at the start and everything at the end', () {
    final fill = measure();

    for (var i = 0; i < text.length; i++) {
      expect(fill.reveal(i, 0), 0);
      expect(fill.reveal(i, 1), closeTo(1, 1e-9));
    }
  });
}
