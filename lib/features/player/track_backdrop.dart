import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'animated_music_player.dart' show AlbumCover;
import 'player_controller.dart';

/// The base colour under the blurred cover of the players.
Color trackBackdropColor(PlayerTrack track) => Color.alphaBlend(
      track.color.withValues(alpha: .35),
      const Color(0xFF191919),
    );

/// The dimmed, blurred cover that fills the players and, when turned on, the
/// bottom bar. Put it into a [Stack] inside a clipping parent.
class TrackBackdrop extends StatelessWidget {
  const TrackBackdrop({super.key, required this.track});

  final PlayerTrack track;

  @override
  Widget build(BuildContext context) {
    final extent = MediaQuery.sizeOf(context).height;
    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: [
          Opacity(
            opacity: .30,
            child: ImageFiltered(
              imageFilter: ui.ImageFilter.blur(sigmaX: 54, sigmaY: 54),
              child: SizedBox.expand(
                child: FittedBox(
                  fit: BoxFit.cover,
                  child: SizedBox(
                    width: extent,
                    height: extent,
                    child: AlbumCover(track: track, size: extent),
                  ),
                ),
              ),
            ),
          ),
          ColoredBox(color: Colors.black.withValues(alpha: .34)),
        ],
      ),
    );
  }
}
