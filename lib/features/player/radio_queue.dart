/// Pure helpers for building the autoplay queue. No plugins or network here,
/// so the rules can be tested in isolation.
library;

import 'dart:async';

import 'player_controller.dart';

/// One recommendation source. It may throw; a failed source is skipped.
typedef RadioSource = Future<List<PlayerTrack>> Function();

/// The sources for one seed track, best first.
class RadioSources {
  const RadioSources({this.primary, this.fallbacks = const <RadioSource>[]});

  final RadioSource? primary;
  final List<RadioSource> fallbacks;
}

final RegExp _decoration = RegExp(
  r'[\(\[][^\)\]]*(official|video|audio|lyric|клип|премьера)[^\)\]]*[\)\]]',
  caseSensitive: false,
);
final RegExp _separators = RegExp(r'[^a-zа-яёіїєґ0-9]+');

String normalizeTrackText(String value) => value
    .toLowerCase()
    .replaceAll(_decoration, ' ')
    .replaceAll(_separators, ' ')
    .trim();

/// The same song can arrive with a Deezer ID from one source and a YouTube
/// Music ID from another, so the queue also compares title and artist.
String trackTextKey(PlayerTrack track) {
  var title = normalizeTrackText(track.title);
  final artist = normalizeTrackText(track.artist);
  // Video uploads are often titled "Artist - Song".
  if (artist.isNotEmpty && title.startsWith('$artist ')) {
    title = title.substring(artist.length + 1);
  }
  // Titles made only of symbols must not all collapse into one key.
  return '${title.isEmpty ? track.title : title}|'
      '${artist.isEmpty ? track.artist : artist}';
}

/// Returns [candidates] in order, without repeats and without anything that
/// matches a track in [exclude].
List<PlayerTrack> uniqueTracks(
  Iterable<PlayerTrack> candidates, {
  Iterable<PlayerTrack> exclude = const <PlayerTrack>[],
}) {
  final ids = <int>{};
  final texts = <String>{};
  for (final track in exclude) {
    final id = track.deezerId;
    if (id != null) ids.add(id);
    texts.add(trackTextKey(track));
  }
  final result = <PlayerTrack>[];
  for (final track in candidates) {
    final id = track.deezerId;
    final text = trackTextKey(track);
    if (texts.contains(text) || (id != null && ids.contains(id))) continue;
    if (id != null) ids.add(id);
    texts.add(text);
    result.add(track);
  }
  return result;
}

/// The first credited artist: "A, B" and "A feat. B" both give "A".
String primaryArtist(String artist) => artist
    .split(RegExp(r',|\s+(feat\.?|ft\.)\s+', caseSensitive: false))
    .first
    .trim();

/// Whether [candidate] credits [wanted] as a whole name, so that "The Weeknd"
/// does not match "The Neighbourhood".
bool artistMatches(String candidate, String wanted) {
  final name = normalizeTrackText(wanted);
  return name.isNotEmpty &&
      ' ${normalizeTrackText(candidate)} '.contains(' $name ');
}

/// Takes one item from each list in turn, so one artist does not fill the queue.
List<PlayerTrack> interleaveTracks(List<List<PlayerTrack>> groups) {
  final result = <PlayerTrack>[];
  for (var i = 0; groups.any((group) => i < group.length); i++) {
    for (final group in groups) {
      if (i < group.length) result.add(group[i]);
    }
  }
  return result;
}

/// Runs the sources and reports every non-empty batch as soon as it arrives.
///
/// The primary source gets [headStart] to answer alone. After that the
/// fallbacks run alongside it, so a slow or empty primary never leaves the
/// player waiting.
Future<void> collectRadio({
  required RadioSources sources,
  required void Function(List<PlayerTrack> batch) onBatch,
  required bool Function() isSatisfied,
  Duration headStart = const Duration(seconds: 3),
}) async {
  Future<void> run(RadioSource source) async {
    try {
      final batch = await source();
      if (batch.isNotEmpty) onBatch(batch);
    } catch (_) {
      // A temporary source failure must not stop the other sources.
    }
  }

  Future<void>? first;
  final primary = sources.primary;
  if (primary != null) {
    final gate = Completer<void>();
    void open() {
      if (!gate.isCompleted) gate.complete();
    }

    final timer = Timer(headStart, open);
    first = run(primary).whenComplete(open);
    await gate.future;
    timer.cancel();
  }

  for (final fallback in sources.fallbacks) {
    if (isSatisfied()) break;
    await run(fallback);
  }
  if (first != null) await first;
}

final RegExp _credits = RegExp(
  r'\s*[\(\[]\s*(feat|ft|prod|with|при уч)\b[^\)\]]*[\)\]]|\s+(feat\.|ft\.|prod\. by)\s.*$',
  caseSensitive: false,
);
final RegExp _cyrillic = RegExp('[а-яё]', caseSensitive: false);

/// Whether a search result is the wanted recording. Featured and producer
/// credits are ignored; remixes and live versions still differ.
bool isSameRecording({
  required String title,
  required String artist,
  required Duration duration,
  required String wantedTitle,
  required String wantedArtist,
  required Duration wantedDuration,
}) {
  String clean(String value, String by) => normalizeTrackText(value
      .replaceAll(_credits, '')
      .replaceFirst(
        RegExp('^\\s*${RegExp.escape(by)}\\s*[-–—]\\s*', caseSensitive: false),
        '',
      ));

  final wantedBy = primaryArtist(wantedArtist);
  if (clean(title, wantedBy) != clean(wantedTitle, wantedBy)) return false;
  final difference = (duration.inSeconds - wantedDuration.inSeconds).abs();
  final timed = wantedDuration != Duration.zero && duration != Duration.zero;
  if (artistMatches(artist, wantedBy)) return !timed || difference <= 7;
  // The same name written in another alphabet: only a near-exact length.
  return timed &&
      difference <= 2 &&
      _cyrillic.hasMatch(artist) != _cyrillic.hasMatch(wantedBy);
}
