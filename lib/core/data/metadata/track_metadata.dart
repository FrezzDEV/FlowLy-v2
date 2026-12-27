import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../../features/player/player_controller.dart';
import '../../../features/player/radio_queue.dart';
import 'cover_url.dart';

class ArtistCredit {
  const ArtistCredit(this.name, {this.id, this.picture});

  final String name;
  final int? id;
  final String? picture;
}

class TrackMetadata {
  const TrackMetadata({
    this.credits = const <ArtistCredit>[],
    this.coverUrl,
    this.explicit = false,
    this.releaseDate,
  });

  final List<ArtistCredit> credits;
  final String? coverUrl;
  final bool explicit;
  final DateTime? releaseDate;
}

bool isNewRelease(DateTime? date, DateTime now) =>
    date != null &&
    !date.isAfter(now) &&
    now.difference(date) <= const Duration(days: 30);

final RegExp _creditSeparator = RegExp(
  r'\s*,\s+|\s*;\s*|\s+(?:feat\.?|ft\.)\s+',
  caseSensitive: false,
);

/// "A, B feat. C" gives A, B and C. "&" stays: it is often part of one name.
List<String> splitArtistNames(String artist) {
  final names = artist
      .split(_creditSeparator)
      .map((name) => name.trim())
      .where((name) => name.isNotEmpty)
      .toList(growable: false);
  return names.isEmpty ? <String>[artist] : names;
}

/// Deezer's synthetic range is used by the server for YouTube Music tracks.
bool _isDeezerId(int? id) => id != null && id > 0 && id < 8000000000000000000;

/// Full artist credits and a large cover for the track being shown.
///
/// Deezer lists every contributor only on the single-track endpoint, so the
/// lists the app gets from search and radio name the main artist alone.
/// iTunes Search and MusicBrainz (with the Cover Art Archive) fill what Deezer
/// lacks: covers, the release date, the explicit mark and guest artists.
class TrackMetadataService extends ChangeNotifier {
  TrackMetadataService({Future<String> Function(Uri uri)? fetch})
      : _fetch = fetch ?? _httpFetch,
        // MusicBrainz allows one request per second.
        _musicBrainzGap = fetch == null
            ? const Duration(milliseconds: 1100)
            : Duration.zero,
        _enabled =
            fetch != null || !Platform.environment.containsKey('FLUTTER_TEST');

  static final TrackMetadataService instance = TrackMetadataService();

  final Future<String> Function(Uri uri) _fetch;
  // Widget tests must not start network requests on their own.
  final bool _enabled;
  final Duration _musicBrainzGap;
  Future<void> _musicBrainzTurn = Future<void>.value();
  final Map<String, TrackMetadata> _cache = <String, TrackMetadata>{};
  final Set<String> _loading = <String>{};

  static Future<String> _httpFetch(Uri uri) async {
    final response = await http.get(uri, headers: {
      'User-Agent': 'FlowLy/0.1.0 (https://github.com/FrezzDEV/FlowLy-v2)',
    }).timeout(const Duration(seconds: 8));
    if (response.statusCode != 200) {
      throw HttpException('HTTP ${response.statusCode}', uri: uri);
    }
    return response.body;
  }

  String _key(PlayerTrack track) =>
      '${track.deezerId}|${track.title}|${track.artist}';

  /// What is known now. Starts loading the rest and notifies when it arrives.
  TrackMetadata of(PlayerTrack track) {
    final cached = _cache[_key(track)];
    if (cached != null) return cached;
    if (_enabled) load(track);
    return const TrackMetadata();
  }

  List<ArtistCredit> creditsFor(PlayerTrack track) {
    final found = of(track).credits;
    final known = splitArtistNames(track.artist);
    if (found.isNotEmpty && found.length >= known.length) return found;
    return <ArtistCredit>[
      for (final name in known)
        ArtistCredit(
          name,
          // The track's ID belongs to the main artist only.
          id: known.length == 1 ? track.deezerArtistId : null,
          picture: known.length == 1 ? track.artistImageUrl : null,
        ),
    ];
  }

  String artistLine(PlayerTrack track) {
    final found = of(track).credits;
    return found.length > splitArtistNames(track.artist).length
        ? found.map((credit) => credit.name).join(', ')
        : track.artist;
  }

  /// The track's own cover, unless it is missing or a video frame.
  String? coverFor(PlayerTrack track) {
    final own = track.imageUrl;
    if (own != null && own.isNotEmpty && !isVideoFrame(own)) {
      return highResCover(own);
    }
    return of(track).coverUrl ?? (own == null || own.isEmpty ? null : own);
  }

  Future<void> load(PlayerTrack track) async {
    final key = _key(track);
    if (_cache.containsKey(key) || !_loading.add(key)) return;
    var result = const TrackMetadata();
    var failed = false;
    // One source failing must not hide what the others know.
    Future<void> ask(Future<TrackMetadata?> Function() source) async {
      try {
        final found = await source();
        if (found != null) result = _merge(result, found);
      } catch (_) {
        failed = true;
      }
    }

    void publish() {
      _cache[key] = result;
      if (_cache.length > 200) _cache.remove(_cache.keys.first);
      notifyListeners();
    }

    try {
      await ask(() => _fromDeezer(track));
      if (result.coverUrl == null) await ask(() => _fromItunes(track));
      if (result.coverUrl == null || result.credits.length < 2) {
        // Show what is here; MusicBrainz may make us wait for our turn.
        if (result.coverUrl != null) publish();
        await ask(() => _fromMusicBrainz(track, result.coverUrl == null));
      }
      // Nothing at all after a failure: try again on the next view.
      final empty = result.coverUrl == null && result.credits.isEmpty;
      if (!(failed && empty)) publish();
    } finally {
      _loading.remove(key);
    }
  }

  TrackMetadata _merge(TrackMetadata first, TrackMetadata next) =>
      TrackMetadata(
        credits: next.credits.length > first.credits.length
            ? next.credits
            : first.credits,
        coverUrl: first.coverUrl ?? next.coverUrl,
        explicit: first.explicit || next.explicit,
        releaseDate: first.releaseDate ?? next.releaseDate,
      );

  Future<TrackMetadata?> _fromMusicBrainz(
    PlayerTrack track,
    bool needsCover,
  ) async {
    String quoted(String value) =>
        '"${value.replaceAll(RegExp(r'["\\]'), ' ')}"';
    final turn = _musicBrainzTurn;
    _musicBrainzTurn =
        turn.then((_) => Future<void>.delayed(_musicBrainzGap));
    await turn;
    final found = await _json(Uri.https('musicbrainz.org', '/ws/2/recording', {
      'query': 'recording:${quoted(track.title)} AND '
          'artist:${quoted(primaryArtist(track.artist))}',
      'fmt': 'json',
      'limit': '5',
    }));
    for (final row
        in (found['recordings'] as List? ?? const []).whereType<Map>()) {
      final names = <String>[
        for (final credit
            in (row['artist-credit'] as List? ?? const []).whereType<Map>())
          '${credit['name'] ?? ''}'.trim(),
      ]..removeWhere((name) => name.isEmpty);
      final millis = row['length'] as num?;
      if (!_matches(track, row['title'], names.join(', '),
          millis == null ? null : millis / 1000)) {
        continue;
      }
      String? cover;
      final releases = (row['releases'] as List? ?? const []).whereType<Map>();
      if (needsCover) {
        for (final release in releases.take(3)) {
          cover = await _archiveCover('${release['id']}');
          if (cover != null) break;
        }
      }
      return TrackMetadata(
        credits: [for (final name in names) ArtistCredit(name)],
        coverUrl: cover,
        releaseDate: DateTime.tryParse('${row['first-release-date'] ?? ''}'),
      );
    }
    return null;
  }

  /// The front cover of a MusicBrainz release, if the archive has one.
  Future<String?> _archiveCover(String releaseId) async {
    try {
      final data = await _json(
          Uri.https('coverartarchive.org', '/release/$releaseId'));
      for (final image
          in (data['images'] as List? ?? const []).whereType<Map>()) {
        if (image['front'] != true) continue;
        final sizes = image['thumbnails'];
        final url = sizes is Map
            ? sizes['1200'] ?? sizes['large'] ?? image['image']
            : image['image'];
        if (url != null) return '$url'.replaceFirst('http://', 'https://');
      }
    } catch (_) {
      // Many releases have no art; the archive answers 404.
    }
    return null;
  }

  Future<Map<String, dynamic>> _json(Uri uri) async {
    final decoded = jsonDecode(await _fetch(uri));
    if (decoded is! Map<String, dynamic> || decoded['error'] != null) {
      throw const FormatException('Invalid metadata response');
    }
    return decoded;
  }

  bool _matches(PlayerTrack track, Object? title, Object? artist, num? seconds) =>
      isSameRecording(
        title: '${title ?? ''}',
        artist: '${artist ?? ''}',
        duration: Duration(seconds: seconds?.toInt() ?? 0),
        wantedTitle: track.title,
        wantedArtist: track.artist,
        wantedDuration: track.duration,
      );

  Future<TrackMetadata?> _fromDeezer(PlayerTrack track) async {
    var id = track.deezerId;
    if (!_isDeezerId(id)) {
      final found = await _json(Uri.https('api.deezer.com', '/search', {
        'q': '${primaryArtist(track.artist)} ${track.title}',
        'limit': '5',
      }));
      id = null;
      for (final row in (found['data'] as List? ?? const []).whereType<Map>()) {
        final artist = row['artist'];
        if (_matches(track, row['title'], artist is Map ? artist['name'] : null,
            row['duration'] as num?)) {
          id = (row['id'] as num?)?.toInt();
          break;
        }
      }
    }
    if (id == null) return null;

    final data = await _json(Uri.https('api.deezer.com', '/track/$id'));
    final credits = <ArtistCredit>[];
    final seen = <String>{};
    for (final row
        in (data['contributors'] as List? ?? const []).whereType<Map>()) {
      final name = '${row['name'] ?? ''}'.trim();
      if (name.isEmpty || !seen.add(name.toLowerCase())) continue;
      final picture =
          '${row['picture_xl'] ?? row['picture_big'] ?? ''}'.trim();
      credits.add(ArtistCredit(
        name,
        id: (row['id'] as num?)?.toInt(),
        picture: picture.isEmpty ? null : picture,
      ));
    }
    final album = data['album'];
    final cover = album is Map
        ? '${album['cover_xl'] ?? album['cover_big'] ?? ''}'
        : '';
    return TrackMetadata(
      credits: credits,
      coverUrl: cover.isEmpty ? null : highResCover(cover),
      explicit: data['explicit_lyrics'] == true,
      releaseDate: DateTime.tryParse('${data['release_date'] ?? ''}'),
    );
  }

  Future<TrackMetadata?> _fromItunes(PlayerTrack track) async {
    final found = await _json(Uri.https('itunes.apple.com', '/search', {
      'term': '${primaryArtist(track.artist)} ${track.title}',
      'entity': 'song',
      'limit': '5',
    }));
    for (final row in (found['results'] as List? ?? const []).whereType<Map>()) {
      final millis = row['trackTimeMillis'] as num?;
      if (!_matches(track, row['trackName'], row['artistName'],
          millis == null ? null : millis / 1000)) {
        continue;
      }
      final cover = '${row['artworkUrl100'] ?? ''}';
      return TrackMetadata(
        coverUrl: cover.isEmpty ? null : highResCover(cover),
        explicit: row['trackExplicitness'] == 'explicit',
        releaseDate: DateTime.tryParse('${row['releaseDate'] ?? ''}'),
      );
    }
    return null;
  }

  /// Finds the Deezer artist for a tapped name, so that its own profile opens.
  Future<ArtistCredit> resolveArtist(ArtistCredit credit) async {
    if (credit.id != null) return credit;
    try {
      final found = await _json(Uri.https('api.deezer.com', '/search/artist', {
        'q': credit.name,
        'limit': '10',
      }));
      final wanted = normalizeTrackText(credit.name);
      for (final row in (found['data'] as List? ?? const []).whereType<Map>()) {
        if (normalizeTrackText('${row['name'] ?? ''}') != wanted) continue;
        final picture = '${row['picture_xl'] ?? row['picture_big'] ?? ''}';
        return ArtistCredit(
          '${row['name']}',
          id: (row['id'] as num?)?.toInt(),
          picture: picture.isEmpty ? credit.picture : picture,
        );
      }
    } catch (_) {
      // Keep the tapped name; the profile reports that it could not load.
    }
    return credit;
  }
}
