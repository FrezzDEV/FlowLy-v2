/// A source that can play a track the main source cannot. Providers are
/// independent: a failure in one never stops the others.
library;

/// What a provider is asked to find.
class TrackQuery {
  const TrackQuery({
    required this.title,
    required this.artist,
    required this.duration,
  });

  final String title;
  final String artist;
  final Duration duration;
}

abstract class StreamProvider {
  /// Prefix of the candidate IDs, for example "audius".
  String get name;

  /// False when the provider lacks the credentials it needs.
  bool get isEnabled;

  /// IDs of exact matches, best first. Returns an empty list on any failure.
  Future<List<String>> find(TrackQuery query);

  String streamUrl(String id);
}
