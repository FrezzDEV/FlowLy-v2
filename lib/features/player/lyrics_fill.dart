/// Karaoke fill of a lyric that may wrap onto several rows. The rows are
/// filled strictly one after another, never side by side.
library;

import 'dart:math' as math;

import 'package:flutter/painting.dart';

/// Where a character sits: its wrapped row and horizontal position (0..1).
typedef LyricGlyph = ({int row, double x});

class LyricFill {
  const LyricFill(this.glyphs, this.rowWidths);

  /// One entry per rune of the lyric. [painter] must already be laid out.
  factory LyricFill.measure(TextPainter painter, String text) {
    final rows = painter.computeLineMetrics();
    final glyphs = <LyricGlyph>[];
    LyricGlyph previous = (row: 0, x: 0);
    var offset = 0;
    for (final rune in text.runes) {
      final length = String.fromCharCode(rune).length;
      final boxes = painter.getBoxesForSelection(
        TextSelection(baseOffset: offset, extentOffset: offset + length),
      );
      offset += length;
      // Characters swallowed by a line break or the ellipsis have no box.
      if (boxes.isNotEmpty && rows.isNotEmpty) {
        final box = boxes.first;
        // The centre is unambiguous; the top edge of a row is also the bottom
        // edge of the row above it.
        final center = (box.top + box.bottom) / 2;
        var row = rows.indexWhere(
          (line) => center < line.baseline + line.descent,
        );
        if (row < 0) row = rows.length - 1;
        final width = rows[row].width;
        previous = (
          row: row,
          x: width <= 0
              ? 0.0
              : ((box.left - rows[row].left) / width).clamp(0.0, 1.0).toDouble(),
        );
      }
      glyphs.add(previous);
    }
    return LyricFill(glyphs, [for (final line in rows) line.width]);
  }

  static const double _edge = .12;

  final List<LyricGlyph> glyphs;
  final List<double> rowWidths;

  /// How white the glyph is (0..1) when [fill] (0..1) of the lyric is sung.
  double reveal(int index, double fill) {
    final glyph = glyphs[index];
    var total = 0.0;
    var before = 0.0;
    for (var row = 0; row < rowWidths.length; row++) {
      total += rowWidths[row];
      if (row < glyph.row) before += rowWidths[row];
    }
    if (total <= 0) return fill.clamp(0.0, 1.0).toDouble();
    final width = rowWidths[glyph.row];
    final progress = width <= 0
        ? 1.0
        : ((fill * total - before) / width).clamp(0.0, 1.0).toDouble();
    // The wave fades out at both ends, so a row is completely white before the
    // next one starts.
    final wave = math.sin((glyph.x * 2.4 - fill * 7.0) * math.pi) *
        .045 *
        math.sin(progress * math.pi);
    return softReveal(progress, glyph.x, wave: wave);
  }

  /// A soft edge that shows nothing at progress 0 and everything at 1.
  static double softReveal(double progress, double x, {double wave = 0}) {
    final linear = ((progress * (1 + _edge) + wave - x) / _edge)
        .clamp(0.0, 1.0)
        .toDouble();
    return linear * linear * (3 - 2 * linear);
  }
}
