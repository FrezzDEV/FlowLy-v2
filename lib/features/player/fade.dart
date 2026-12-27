/// Volume near the edges of a track: rises over the first [fade] and falls over
/// the last one. There is a single player, so tracks do not overlap.
double fadeVolume(Duration position, Duration? duration, Duration fade) {
  if (fade <= Duration.zero || duration == null || duration <= fade * 3) {
    return 1;
  }
  final left = duration - position;
  final edge = position < left ? position : left;
  return (edge.inMilliseconds / fade.inMilliseconds).clamp(0.05, 1.0);
}
