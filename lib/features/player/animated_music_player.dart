
import 'package:flutter/material.dart';

import '../../core/data/metadata/track_metadata.dart';
import '../../core/ui/flowly_skeleton.dart';

import 'player_controller.dart';

class AlbumCover extends StatelessWidget {
  const AlbumCover({super.key, required this.track, required this.size});

  final PlayerTrack track;
  final double size;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: TrackMetadataService.instance,
        builder: (context, _) => _cover(),
      );

  Widget _cover() {
    final url = TrackMetadataService.instance.coverFor(track);
    if (url == null || url.isEmpty) {
      return FlowLySkeletonBlock(
        width: size,
        height: size,
        radius: size * 0.08,
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.08),
      child: Image.network(
        url,
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => FlowLySkeletonBlock(
          width: size,
          height: size,
          radius: size * 0.08,
        ),
      ),
    );
  }
}
