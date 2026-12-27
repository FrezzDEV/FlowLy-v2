import 'package:flutter/material.dart';

import '../../core/data/metadata/ai_labels.dart';
import '../../core/data/metadata/track_metadata.dart';
import '../../core/theme/flowly_accent.dart';
import '../player/player_controller.dart';

/// The second line of a search row: "E" for explicit and "Новый" for a recent
/// release, then [text].
class BadgedSubtitle extends StatelessWidget {
  const BadgedSubtitle({
    super.key,
    required this.track,
    required this.text,
    required this.style,
  });

  final PlayerTrack track;
  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge(
            [TrackMetadataService.instance, AiLabels.instance]),
        builder: (context, _) {
          AiLabels.instance.request(track.deezerId);
          final metadata = TrackMetadataService.instance.of(track);
          return Row(
            children: [
              if (metadata.explicit)
                const Padding(
                  padding: EdgeInsets.only(right: 5),
                  child: Icon(Icons.explicit_rounded,
                      size: 17, color: Colors.white54, semanticLabel: '18+'),
                ),
              if (AiLabels.instance.isAi(track.deezerId))
                _badge('AI', Colors.white24, Colors.white),
              if (isNewRelease(metadata.releaseDate, DateTime.now()))
                _badge(
                  'Новый',
                  FlowLyAccent.color.withValues(alpha: .18),
                  FlowLyAccent.color,
                ),
              Expanded(
                child: Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style,
                ),
              ),
            ],
          );
        },
      );

  Widget _badge(String label, Color background, Color color) => Container(
        margin: const EdgeInsets.only(right: 6),
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
      );
}
