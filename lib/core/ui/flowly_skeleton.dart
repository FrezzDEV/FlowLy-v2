import 'package:flutter/material.dart';

/// Dark shimmer placeholder used for track and playlist artwork in FlowLy.
class FlowLySkeletonBlock extends StatefulWidget {
  const FlowLySkeletonBlock({
    super.key,
    this.width,
    this.height = 14,
    this.radius = 8,
  });

  final double? width;
  final double height;
  final double radius;

  @override
  State<FlowLySkeletonBlock> createState() => _FlowLySkeletonBlockState();
}

class _FlowLySkeletonBlockState extends State<FlowLySkeletonBlock>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1350),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final shift = -1.5 + (_controller.value * 3);
        return ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (bounds) => LinearGradient(
            begin: Alignment(shift, 0),
            end: Alignment(shift + 1.2, 0),
            colors: const [
              Color(0xFF24272D),
              Color(0xFF39404A),
              Color(0xFF24272D),
            ],
            stops: const [0.15, 0.5, 0.85],
          ).createShader(bounds),
          child: child,
        );
      },
      child: Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          color: const Color(0xFF24272D),
          borderRadius: BorderRadius.circular(widget.radius),
        ),
      ),
    );
  }
}

/// Square artwork placeholder that keeps the same shimmer at every size.
class FlowLyArtworkSkeleton extends StatelessWidget {
  const FlowLyArtworkSkeleton({
    super.key,
    required this.size,
    this.radius = 12,
  });

  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) => FlowLySkeletonBlock(
        width: size,
        height: size,
        radius: radius,
      );
}
