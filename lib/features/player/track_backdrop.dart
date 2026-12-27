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
  const TrackBackdrop({
    super.key,
    required this.track,
    this.spanHeight,
    this.spanTop = 0,
  });

  final PlayerTrack track;

  /// When two boxes share one picture: the height they cover together, and
  /// how far below its top this box starts.
  final double? spanHeight;
  final double spanTop;

  @override
  Widget build(BuildContext context) {
    final extent = MediaQuery.sizeOf(context).height;
    final picture = Stack(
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
    );
    return IgnorePointer(
      child: spanHeight == null
          ? picture
          : ClipRect(
              child: Stack(
                children: [
                  Positioned(
                    top: -spanTop,
                    left: 0,
                    right: 0,
                    height: spanHeight,
                    child: picture,
                  ),
                ],
              ),
            ),
    );
  }
}
