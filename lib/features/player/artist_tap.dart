import 'package:flutter/material.dart';

/// Which of [names], shown as one "A, B" line, lies under the horizontal
/// position [dx]. A tap past the end of the text counts as the last name.
int artistIndexAt({
  required List<String> names,
  required double dx,
  required TextStyle style,
  required TextScaler textScaler,
}) {
  if (names.length < 2) return 0;
  var shown = '';
  for (var i = 0; i < names.length; i++) {
    shown += i == 0 ? names[i] : ', ${names[i]}';
    final painter = TextPainter(
      text: TextSpan(text: shown, style: style),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
      maxLines: 1,
    )..layout();
    final end = painter.width;
    painter.dispose();
    if (dx <= end) return i;
  }
  return names.length - 1;
}
