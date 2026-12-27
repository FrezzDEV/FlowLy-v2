import 'dart:convert';

import 'package:http/http.dart' as http;
import '../metadata/cover_url.dart';

class DeezerTrackData {
  const DeezerTrackData({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    required this.durationSeconds,
    required this.albumCoverUrl,
    required this.artistImageUrl,
    required this.artistId,
    required this.albumId,
    required this.albumTrackCount,
    required this.previewUrl,
    required this.link,
  });

  final int id;
  final String title;
  final String artist;
  final String album;
  final int durationSeconds;
  final String albumCoverUrl;
  final String artistImageUrl;
  final int? artistId;
  final int? albumId;
  final int? albumTrackCount;
  final String previewUrl;
  final String link;
}

class DeezerService {
  DeezerService._();

  static final DeezerService instance = DeezerService._();
  static const _baseUrl = 'https://api.deezer.com';
  static const _flowLyApiBase = String.fromEnvironment('FLOWLY_API_BASE_URL');

  Uri _buildUri(String base, String path, Map<String, String> query) =>
      Uri.parse('$base$path').replace(queryParameters: query);

  Future<String> _fetchBody(
    String directPath,
    String apiPath,
    Map<String, String> query,
  ) async {
    final configuredBase = _flowLyApiBase.trim().replaceFirst(RegExp(r'/+$'), '');
    if (configuredBase.isNotEmpty) {
      try {
        final response = await http
            .get(_buildUri('$configuredBase/api/v1', apiPath, query))
            .timeout(const Duration(seconds: 25));
        if (response.statusCode != 200) {
          throw DeezerApiException('FlowLy API HTTP ${response.statusCode}');
        }
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic> &&
            decoded['error'] == null &&
            decoded['detail'] == null &&
            decoded['data'] is List) {
          return response.body;
        }
        throw const DeezerApiException('Invalid FlowLy API catalog response');
      } catch (error) {
        // Direct Deezer results are not guaranteed to exist in the API cache;
        // using them here can make the next playback request fail with 503.
        throw DeezerApiException('FlowLy API catalog unavailable: $error');
      }
    }

    final response = await http
        .get(_buildUri(_baseUrl, directPath, query))
        .timeout(const Duration(seconds: 12));
    if (response.statusCode != 200) {
      throw DeezerApiException('Deezer HTTP ${response.statusCode}');
    }
    return response.body;
  }

  Future<String> _fetchDirectBody(String path, [Map<String, String> query = const {}]) async {
    final response = await http
        .get(_buildUri(_baseUrl, path, query))
        .timeout(const Duration(seconds: 12));
    if (response.statusCode != 200) {
      throw DeezerApiException('Deezer HTTP ${response.statusCode}');
    }
    return response.body;
  }

  String _transliterateCyrillic(String value) {
    const letters = <String, String>{
      'а':'a','б':'b','в':'v','г':'g','д':'d','е':'e','ё':'yo','ж':'zh',
      'з':'z','и':'i','й':'y','к':'k','л':'l','м':'m','н':'n','о':'o',
      'п':'p','р':'r','с':'s','т':'t','у':'u','ф':'f','х':'kh','ц':'ts',
      'ч':'ch','ш':'sh','щ':'shch','ъ':'','ы':'y','ь':'','э':'e','ю':'yu','я':'ya',
    };
    final result = StringBuffer();
    for (final rune in value.runes) {
      final char = String.fromCharCode(rune);
      result.write(letters[char.toLowerCase()] ?? char);
    }
    return result.toString();
  }

  List<String> _trackQueryVariants(String query) {
    final clean = query.trim();
    final variants = <String>[clean];
    final separator = RegExp(r'\s+[-–—]\s+').firstMatch(clean);
    if (separator != null) {
      final artist = clean.substring(0, separator.start).trim();
      final title = clean.substring(separator.end).trim();
      final latinArtist = _transliterateCyrillic(artist);
      if (latinArtist.toLowerCase() != artist.toLowerCase()) {
        variants.add('$latinArtist $title');
      }
    } else {
      final latin = _transliterateCyrillic(clean);
      if (latin.toLowerCase() != clean.toLowerCase()) variants.add(latin);
    }
    return variants.toSet().toList(growable: false);
  }

  Future<List<DeezerTrackData>> fetchChart({int limit = 40}) async {
    final body = await _fetchBody(
      '/chart/0/tracks',
      '/chart',
      {'limit': '$limit'},
    );
    return _parseTrackList(body);
  }

  Future<List<DeezerTrackData>> fetchTrackRadio(
    int trackId, {
    int limit = 25,
  }) async {
    // Deezer Radio only supplies candidate tracks. Ranking is owned by the
    // local FlowLy recommender and never calls the optional FlowLy API/Last.fm.
    final response = await http
        .get(_buildUri(_baseUrl, '/track/$trackId/radio', {'limit': '$limit'}))
        .timeout(const Duration(seconds: 12));
    if (response.statusCode != 200) {
      throw DeezerApiException('Deezer Radio HTTP ${response.statusCode}');
    }
    return _parseTrackList(response.body);
  }

  Future<List<DeezerTrackData>> searchTracks(
    String query, {
    int limit = 25,
    int offset = 0,
  }) async {
    final cleanQuery = query.trim();
    if (cleanQuery.isEmpty) return const [];
    final combined = <DeezerTrackData>[];
    final seen = <int>{};
    for (final variant in _trackQueryVariants(cleanQuery)) {
      final body = await _fetchBody(
        '/search',
        '/search',
        {'q': variant, 'limit': '$limit', 'index': '$offset', 'provider': 'all'},
      );
      for (final track in _parseTrackList(body)) {
        if (seen.add(track.id)) combined.add(track);
      }
      if (combined.length >= limit) break;
    }
    return combined.take(limit).toList(growable: false);
  }


  Future<List<Map<String, dynamic>>> _fetchCatalogItems(
    String directPath,
    Map<String, String> query,
  ) async {
    // Artist and album search are not proxied by FlowLy-API; call Deezer
    // directly instead of waiting for a guaranteed 404 from the backend.
    final body = await _fetchDirectBody(directPath, query);
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic> || decoded['data'] is! List) {
      throw const DeezerApiException('Invalid catalog search response');
    }
    return (decoded['data'] as List)
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList(growable: false);
  }

  Future<List<Map<String, dynamic>>> searchArtists(String query, {int limit = 25}) =>
      _fetchCatalogItems('/search/artist', {
        'q': query.trim(), 'limit': '$limit',
      });

  Future<List<Map<String, dynamic>>> searchAlbums(String query, {int limit = 25}) =>
      _fetchCatalogItems('/search/album', {
        'q': query.trim(), 'limit': '$limit',
      });

  Future<Map<String, dynamic>> fetchArtistDetails(int artistId) async {
    final body = await _fetchDirectBody('/artist/$artistId');
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic> || decoded['error'] != null) {
      throw const DeezerApiException('Invalid artist response');
    }
    return decoded;
  }

  Future<List<Map<String, dynamic>>> fetchArtistAlbums(int artistId, {int limit = 50}) =>
      _fetchCatalogItems('/artist/$artistId/albums', {'limit': '$limit'});

  Future<List<String>> fetchAlbumGenres(int albumId) async {
    final decoded = jsonDecode(await _fetchDirectBody('/album/$albumId'));
    final genres = decoded is Map ? decoded['genres'] : null;
    final data = genres is Map ? genres['data'] : null;
    return [
      if (data is List)
        for (final genre in data.whereType<Map>().take(2))
          if ('${genre['name'] ?? ''}'.isNotEmpty) '${genre['name']}',
    ];
  }

  Future<List<Map<String, dynamic>>> fetchPopularArtists({int limit = 60}) =>
      _fetchCatalogItems('/chart/0/artists', {'limit': '$limit'});

  Future<List<Map<String, dynamic>>> fetchNewReleases({int limit = 30}) =>
      _fetchCatalogItems('/editorial/0/releases', {'limit': '$limit'});

  Future<List<Map<String, dynamic>>> fetchRelatedArtists(int artistId, {int limit = 12}) =>
      _fetchCatalogItems('/artist/$artistId/related', {'limit': '$limit'});

  /// A public playlist, read straight from Deezer without signing in.
  Future<({String title, List<DeezerTrackData> tracks})> fetchPlaylist(
    int playlistId, {
    int limit = 500,
  }) async {
    Future<Map<String, dynamic>> read(String path,
        [Map<String, String> query = const {}]) async {
      final decoded = jsonDecode(await _fetchDirectBody(path, query));
      if (decoded is! Map<String, dynamic> || decoded['error'] != null) {
        throw const DeezerApiException('Плейлист недоступен или закрыт');
      }
      return decoded;
    }

    final details = await read('/playlist/$playlistId');
    final tracks = <DeezerTrackData>[];
    while (tracks.length < limit) {
      final body = await _fetchDirectBody('/playlist/$playlistId/tracks', {
        'limit': '100',
        'index': '${tracks.length}',
      });
      final page = _parseTrackList(body);
      tracks.addAll(page);
      if (page.isEmpty || jsonDecode(body)['next'] == null) break;
    }
    return (
      title: (details['title'] ?? 'Deezer').toString(),
      tracks: tracks.take(limit).toList(),
    );
  }

  Future<List<DeezerTrackData>> fetchArtistTracks(int artistId, {int limit = 25}) async {
    final body = await _fetchDirectBody('/artist/$artistId/top', {
      'limit': '$limit',
    });
    return _parseTrackList(body);
  }

  Future<List<DeezerTrackData>> fetchAlbumTracks(
    int albumId, {
    int limit = 50,
    Map<String, dynamic>? albumFallback,
  }) async {
    final albumDetailsFuture = _fetchDirectBody('/album/$albumId');
    final tracksBody = await _fetchDirectBody(
      '/album/$albumId/tracks',
      {'limit': '$limit'},
    );
    final tracksPayload = jsonDecode(tracksBody);
    if (tracksPayload is! Map<String, dynamic> || tracksPayload['data'] is! List) {
      throw const DeezerApiException('Invalid album track response');
    }

    // Keep the search-result metadata as a fallback so a temporary album-detail
    // endpoint failure never strips the artwork from all tracks in the album.
    var album = Map<String, dynamic>.from(albumFallback ?? const {});
    try {
      final albumPayload = jsonDecode(await albumDetailsFuture);
      if (albumPayload is Map<String, dynamic>) {
        album = {...album, ...albumPayload};
      }
    } catch (_) {
      if (album.isEmpty) rethrow;
    }

    final rows = (tracksPayload['data'] as List).whereType<Map>().map((raw) {
      final track = Map<String, dynamic>.from(raw);
      track['album'] = album;
      return track;
    }).toList(growable: false);
    return _parseTrackList(jsonEncode({'data': rows}));
  }

  List<DeezerTrackData> _parseTrackList(String body) {
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) {
      throw const DeezerApiException('Invalid Deezer response');
    }
    if (decoded['error'] != null || decoded['detail'] != null) {
      throw DeezerApiException((decoded['error'] ?? decoded['detail']).toString());
    }
    final raw = decoded['data'];
    if (raw is! List) {
      throw const DeezerApiException('Deezer response does not contain a track list');
    }

    return raw.whereType<Map<String, dynamic>>().map((item) {
      final artist = item['artist'];
      final album = item['album'];
      final title = (item['title'] ?? '').toString().trim();
      final artistName = artist is Map
          ? (artist['name'] ?? '').toString().trim()
          : '';
      final albumName = album is Map
          ? (album['title'] ?? '').toString().trim()
          : '';
      final albumCover = album is Map
          ? (album['cover_xl'] ??
                  album['cover_big'] ??
                  album['cover_medium'] ??
                  '')
              .toString()
          : '';
      final artistPicture = artist is Map
          ? (artist['picture_xl'] ??
                  artist['picture_big'] ??
                  artist['picture_medium'] ??
                  '')
              .toString()
          : '';
      final id = item['id'] is num ? (item['id'] as num).toInt() : 0;
      final duration = item['duration'] is num
          ? (item['duration'] as num).toInt()
          : 0;
      final artistId = artist is Map && artist['id'] is num
          ? (artist['id'] as num).toInt()
          : null;
      final albumId = album is Map && album['id'] is num
          ? (album['id'] as num).toInt()
          : null;
      final trackCount = album is Map && album['nb_tracks'] is num
          ? (album['nb_tracks'] as num).toInt()
          : null;

      return DeezerTrackData(
        id: id,
        title: title,
        artist: artistName,
        album: albumName,
        durationSeconds: duration,
        albumCoverUrl: highResCover(albumCover),
        artistImageUrl: artistPicture,
        artistId: artistId,
        albumId: albumId,
        albumTrackCount: trackCount,
        previewUrl: (item['preview'] ?? '').toString(),
        link: (item['link'] ?? '').toString(),
      );
    }).where((track) =>
        track.id > 0 && track.title.isNotEmpty && track.artist.isNotEmpty)
        .toList(growable: false);
  }
}

class DeezerApiException implements Exception {
  const DeezerApiException(this.message);

  final String message;

  @override
  String toString() => message;
}
