/// Favorite artists give their own tracks to "For you" and to autoplay.
/// No plugins or network here: the loader is injected, so the rules can be
/// tested in isolation.
library;

import 'player_controller.dart';
import 'radio_queue.dart';

/// Tracks found for one favorite artist.
class ArtistCatalog {
  const ArtistCatalog({
    required this.name,
    required this.tracks,
    required this.related,
    required this.fetchedAt,
    this.artistId,
  });

  final String name;
  final int? artistId;
  final List<PlayerTrack> tracks;

  /// Songs by similar artists.
  final List<PlayerTrack> related;
  final DateTime fetchedAt;
}

typedef ArtistCatalogLoader = Future<ArtistCatalog> Function(String name);

/// Whether [track] credits [artist] as a whole name ("A, B" and "A feat. B").
bool creditsArtist(String track, String artist) {
  final wanted = normalizeTrackText(artist);
  if (wanted.isEmpty) return false;
  if (normalizeTrackText(track) == wanted) return true;
  return track
      .split(RegExp(r',|;|\s+(feat\.?|ft\.|x|&)\s+', caseSensitive: false))
      .any((part) => normalizeTrackText(part) == wanted);
}

class FavoriteArtistPool {
  FavoriteArtistPool({this.maxAge = const Duration(hours: 12)});

  final Duration maxAge;
  static const int artistsPerRefresh = 6;

  final Map<String, ArtistCatalog> _catalogs = <String, ArtistCatalog>{};
  List<String> _names = const <String>[];
  int _cursor = 0;

  Iterable<ArtistCatalog> get catalogs => [
        for (final name in _names)
          if (_catalogs[name.toLowerCase()] != null)
            _catalogs[name.toLowerCase()]!,
      ];

  /// Own songs of the favorites, one artist at a time.
  List<PlayerTrack> get tracks => uniqueTracks(
        interleaveTracks([for (final item in catalogs) item.tracks]),
      );

  List<PlayerTrack> get related => uniqueTracks(
        interleaveTracks([for (final item in catalogs) item.related]),
        exclude: tracks,
      );

  /// Sets the selection. Removed artists lose their tracks immediately.
  void select(Iterable<String> names) {
    _names = List<String>.unmodifiable(names);
    final kept = {for (final name in _names) name.toLowerCase()};
    _catalogs.removeWhere((key, _) => !kept.contains(key));
  }

  void restore(Iterable<ArtistCatalog> stored) {
    final kept = {for (final name in _names) name.toLowerCase()};
    for (final item in stored) {
      final key = item.name.toLowerCase();
      if (kept.contains(key)) _catalogs.putIfAbsent(key, () => item);
    }
  }

  /// Loads new artists first, then stale ones, a few per call. A failed or
  /// empty answer keeps what was there before.
  Future<void> refresh(
    ArtistCatalogLoader load, {
    void Function()? onChanged,
    DateTime? now,
  }) async {
    final time = now ?? DateTime.now();
    final missing = <String>[];
    final stale = <String>[];
    for (final name in _names) {
      final current = _catalogs[name.toLowerCase()];
      if (current == null) {
        missing.add(name);
      } else if (time.difference(current.fetchedAt) >= maxAge) {
        stale.add(name);
      }
    }
    final due = [...missing, ...stale];
    if (due.isEmpty) return;
    // Rotate, so that a long list is eventually covered even with failures.
    final start = _cursor % due.length;
    final batch = [...due.sublist(start), ...due.sublist(0, start)]
        .take(artistsPerRefresh)
        .toList();
    _cursor += batch.length;

    await Future.wait(batch.map((name) async {
      try {
        final catalog = await load(name);
        final key = name.toLowerCase();
        // The artist may have been removed while loading.
        if (!_names.any((item) => item.toLowerCase() == key)) return;
        if (catalog.tracks.isEmpty && catalog.related.isEmpty) return;
        _catalogs[key] = catalog;
        onChanged?.call();
      } catch (_) {
        // Optional source; playback must not depend on it.
      }
    }));
  }
}

/// Builds the "For you" list: up to 60% favorites, at most [perArtist] songs
/// by one artist and, where possible, no artist twice in a row.
List<PlayerTrack> blendFavorites({
  required List<PlayerTrack> favorites,
  required List<PlayerTrack> others,
  int limit = 24,
  int perArtist = 3,
}) {
  final own = uniqueTracks(favorites);
  final rest = uniqueTracks(others, exclude: own);
  final counts = <String, int>{};
  final result = <PlayerTrack>[];
  var ownCount = 0;

  String artistOf(PlayerTrack track) =>
      normalizeTrackText(primaryArtist(track.artist));

  PlayerTrack? take(List<PlayerTrack> source) {
    source.removeWhere((item) => (counts[artistOf(item)] ?? 0) >= perArtist);
    if (source.isEmpty) return null;
    final last = result.isEmpty ? null : artistOf(result.last);
    final index = source.indexWhere((item) => artistOf(item) != last);
    return source.removeAt(index < 0 ? 0 : index);
  }

  while (result.length < limit) {
    // Positions 1, 2 and 4 of every five belong to favorites.
    final wantsOwn = const {0, 1, 3}.contains(result.length % 5) &&
        ownCount < (limit * 0.6).floor();
    var next = take(wantsOwn ? own : rest);
    var isOwn = wantsOwn;
    if (next == null) {
      next = take(wantsOwn ? rest : own);
      isOwn = !wantsOwn;
    }
    if (next == null) break;
    if (isOwn) ownCount++;
    final artist = artistOf(next);
    counts[artist] = (counts[artist] ?? 0) + 1;
    result.add(next);
  }
  return result;
}

/// Makes every [every]th autoplay track one by a favorite artist. [upcoming]
/// is what is already queued and stays untouched; the result is what to append.
List<PlayerTrack> weaveFavorites({
  required List<PlayerTrack> upcoming,
  required List<PlayerTrack> fresh,
  required List<PlayerTrack> favorites,
  required Iterable<String> names,
  required String seedArtist,
  int every = 4,
}) {
  if (favorites.isEmpty) return fresh;
  bool isFavorite(PlayerTrack track) =>
      names.any((name) => creditsArtist(track.artist, name));

  var others = 0;
  for (final track in upcoming.reversed) {
    if (isFavorite(track)) break;
    others++;
  }

  final pool = uniqueTracks(favorites, exclude: [...upcoming, ...fresh]);
  // The artist closest to the current one goes first.
  final seed = primaryArtist(seedArtist);
  final ordered = [
    ...pool.where((item) => creditsArtist(item.artist, seed)),
    ...pool.where((item) => !creditsArtist(item.artist, seed)),
  ];

  final result = <PlayerTrack>[];
  for (final track in fresh) {
    if (isFavorite(track)) {
      others = 0;
    } else if (others >= every - 1 && ordered.isNotEmpty) {
      result.add(ordered.removeAt(0));
      others = 0;
    }
    result.add(track);
    if (!isFavorite(track)) others++;
  }
  return result;
}

const Map<String, List<String>> _tagWords = {
  'ai': ['ai', 'ии'],
  'hardstyle': ['hardstyle'],
  'hardtekk': ['hardtekk'],
  'slowed': ['slowed'],
  'speed_up': ['speed up', 'sped up'],
  'reverb': ['reverb'],
  'nightcore': ['nightcore'],
  'phonk': ['phonk'],
  'funk': ['funk'],
  'remix': ['remix', 'ремикс'],
  'cover': ['cover', 'кавер'],
  'parody': ['parody', 'пародия'],
  'mashup': ['mashup', 'мэшап'],
  'acoustic': ['acoustic', 'акустика'],
  'live': ['live', 'концерт'],
  'instrumental': ['instrumental', 'инструментал'],
};

/// Version markers usually sit in brackets or after a dash. Plain title words
/// are ignored, so that "Live and Let Die" is not treated as a live version.
final RegExp _versionPart = RegExp(r'[\(\[]([^\)\]]*)[\)\]]|\s[-–—|]\s(.*)$');

bool isExcludedVersion(PlayerTrack track, Set<String> excludedTags) {
  if (excludedTags.isEmpty) return false;
  final parts = _versionPart
      .allMatches(track.title)
      .map((match) => match.group(1) ?? match.group(2) ?? '')
      .join(' ');
  final haystack = ' ${normalizeTrackText(parts)} ';
  return excludedTags.any((tag) =>
      (_tagWords[tag] ?? const <String>[])
          .any((word) => haystack.contains(' $word ')));
}
