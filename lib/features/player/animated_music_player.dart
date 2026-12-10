
import 'package:flutter/material.dart';

import '../../core/ui/flowly_skeleton.dart';

import 'player_controller.dart';

class AlbumCover extends StatelessWidget {
  const AlbumCover({super.key, required this.track, required this.size});

  final PlayerTrack track;
  final double size;

  @override
  Widget build(BuildContext context) => FlowLySkeletonBlock(
        width: size,
        height: size,
        radius: size * 0.08,
      );
}
