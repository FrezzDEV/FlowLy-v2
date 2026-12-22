import 'dart:convert';

import 'package:http/http.dart' as http;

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
            .timeout(const Duration(seconds: 20));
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
        // Never bypass the configured backend: direct Deezer results are not
        // cached in FlowLy API and will fail on the next /stream request.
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
    final body = await _fetchBody(
      '/search',
      '/search',
      {'q': cleanQuery, 'limit': '$limit', 'index': '$offset'},
    );
    return _parseTrackList(body);
  }


  Future<Map<String, dynamic>> _fetchObject(String path) async {
    final response = await http.get(Uri.parse('$_baseUrl$path'))
        .timeout(const Duration(seconds: 12));
    if (response.statusCode != 200) {
      throw DeezerApiException('Deezer HTTP ${response.statusCode}');
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic> || decoded['error'] != null) {
      throw DeezerApiException('Invalid Deezer response: ${decoded is Map ? decoded['error'] : 'object expected'}');
    }
    return decoded;
  }

  Future<List<Map<String, dynamic>>> _fetchList(String path) async {
    final response = await http.get(Uri.parse('$_baseUrl$path'))
        .timeout(const Duration(seconds: 12));
    if (response.statusCode != 200) {
      throw DeezerApiException('Deezer HTTP ${response.statusCode}');
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic> || decoded['error'] != null || decoded['data'] is! List) {
      throw DeezerApiException('Invalid Deezer list response');
    }
    return (decoded['data'] as List).whereType<Map<String, dynamic>>().toList();
  }

  Future<DeezerArtistData> fetchArtist(int artistId) async {
    final data = await _fetchObject('/artist/$artistId');
    return DeezerArtistData(
      id: artistId,
      name: (data['name'] ?? '').toString(),
      pictureUrl: (data['picture_xl'] ?? data['picture_big'] ?? data['picture_medium'] ?? '').toString(),
      fans: data['nb_fan'] is num ? (data['nb_fan'] as num).toInt() : 0,
      albumCount: data['nb_album'] is num ? (data['nb_album'] as num).toInt() : 0,
    );
  }

  Future<List<DeezerAlbumData>> fetchArtistAlbums(int artistId) async {
    final rows = await _fetchList('/artist/$artistId/albums?limit=100');
    return rows.map((item) => DeezerAlbumData(
      id: item['id'] is num ? (item['id'] as num).toInt() : 0,
      title: (item['title'] ?? '').toString(),
      coverUrl: (item['cover_xl'] ?? item['cover_big'] ?? item['cover_medium'] ?? '').toString(),
      releaseDate: (item['release_date'] ?? '').toString(),
      trackCount: item['nb_tracks'] is num ? (item['nb_tracks'] as num).toInt() : 0,
      artistId: artistId,
      artist: (item['artist'] is Map ? (item['artist']['name'] ?? '') : '').toString(),
    )).where((album) => album.id > 0 && album.title.isNotEmpty).toList();
  }

  Future<List<DeezerTrackData>> fetchArtistTopTracks(int artistId, {int limit = 50}) async {
    final rows = await _fetchList('/artist/$artistId/top?limit=$limit');
    return rows.map(_trackFromMap).whereType<DeezerTrackData>().toList();
  }

  Future<List<DeezerTrackData>> fetchAlbumTracks(DeezerAlbumData album) async {
    final rows = await _fetchList('/album/${album.id}/tracks?limit=100');
    return rows.map((item) {
      final track = _trackFromMap(item, albumOverride: album);
      return track;
    }).whereType<DeezerTrackData>().toList();
  }

  DeezerTrackData? _trackFromMap(Map<String, dynamic> item, {DeezerAlbumData? albumOverride}) {
    final artist = item['artist'];
    final album = item['album'];
    final id = item['id'] is num ? (item['id'] as num).toInt() : 0;
    final title = (item['title'] ?? '').toString().trim();
    if (id <= 0 || title.isEmpty) return null;
    return DeezerTrackData(
      id: id,
      title: title,
      artist: albumOverride?.artist.isNotEmpty == true
          ? albumOverride!.artist
          : (artist is Map ? (artist['name'] ?? '').toString() : ''),
      album: albumOverride?.title ?? (album is Map ? (album['title'] ?? '').toString() : ''),
      durationSeconds: item['duration'] is num ? (item['duration'] as num).toInt() : 0,
      albumCoverUrl: albumOverride?.coverUrl ?? (album is Map
          ? (album['cover_xl'] ?? album['cover_big'] ?? album['cover_medium'] ?? '').toString()
          : ''),
      artistImageUrl: artist is Map
          ? (artist['picture_xl'] ?? artist['picture_big'] ?? artist['picture_medium'] ?? '').toString()
          : '',
      artistId: albumOverride?.artistId ?? (artist is Map && artist['id'] is num ? (artist['id'] as num).toInt() : null),
      albumId: albumOverride?.id ?? (album is Map && album['id'] is num ? (album['id'] as num).toInt() : null),
      albumTrackCount: albumOverride?.trackCount ?? (album is Map && album['nb_tracks'] is num ? (album['nb_tracks'] as num).toInt() : null),
      previewUrl: (item['preview'] ?? '').toString(),
      link: (item['link'] ?? '').toString(),
    );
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
        albumCoverUrl: albumCover,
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


class DeezerArtistData {
  const DeezerArtistData({required this.id, required this.name, required this.pictureUrl, required this.fans, required this.albumCount});
  final int id;
  final String name;
  final String pictureUrl;
  final int fans;
  final int albumCount;
}

class DeezerAlbumData {
  const DeezerAlbumData({required this.id, required this.title, required this.coverUrl, required this.releaseDate, required this.trackCount, required this.artistId, required this.artist});
  final int id;
  final String title;
  final String coverUrl;
  final String releaseDate;
  final int trackCount;
  final int artistId;
  final String artist;
}

class DeezerApiException implements Exception {
  const DeezerApiException(this.message);

  final String message;

  @override
  String toString() => message;
}
