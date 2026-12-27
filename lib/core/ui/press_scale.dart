import 'package:flutter/material.dart';

/// Shrinks the child a little while it is pressed. A quick tap still plays the
/// whole animation.
class PressScale extends StatefulWidget {
  const PressScale({super.key, required this.builder});

  /// Pass `onHighlightChanged` to the tappable child.
  final Widget Function(ValueChanged<bool> onHighlightChanged) builder;

  @override
  State<PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<PressScale>
    with SingleTickerProviderStateMixin {
  late final AnimationController _press = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 90),
    reverseDuration: const Duration(milliseconds: 140),
  );
  bool _held = false;

  void _changed(bool pressed) {
    _held = pressed;
    if (pressed) {
      _press.forward();
    } else if (mounted) {
      _press.forward().then((_) {
        if (mounted && !_held) _press.reverse();
      });
    }
  }

  @override
  void dispose() {
    _press.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ScaleTransition(
        scale: Tween<double>(begin: 1, end: .93).animate(_press),
        child: widget.builder(_changed),
      );
}
