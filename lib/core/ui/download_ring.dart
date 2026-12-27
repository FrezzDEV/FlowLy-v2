import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A spinning ring with the downloaded share, 1–100 %, in the middle.
class DownloadRing extends StatefulWidget {
  const DownloadRing({
    super.key,
    required this.progress,
    this.color = Colors.white,
    this.size = 36,
  });

  /// 0..1.
  final double progress;
  final Color color;
  final double size;

  @override
  State<DownloadRing> createState() => _DownloadRingState();
}

class _DownloadRingState extends State<DownloadRing>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1000),
  )..repeat();

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final percent = (widget.progress * 100).floor().clamp(1, 100);
    return Semantics(
      label: 'Загрузка $percent%',
      excludeSemantics: true,
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            RotationTransition(
              turns: _spin,
              child: CustomPaint(
                size: Size.square(widget.size),
                painter: _ArcPainter(widget.color),
              ),
            ),
            Text(
              '$percent%',
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                color: widget.color,
                fontSize: widget.size * .26,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ArcPainter extends CustomPainter {
  const _ArcPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawArc(
      (Offset.zero & size).deflate(1.5),
      -math.pi / 2,
      math.pi * 1.55,
      false,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_ArcPainter old) => old.color != color;
}
