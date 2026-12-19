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

  Uri _requestUri(String directPath, String apiPath, Map<String, String> query) {
    if (_flowLyApiBase.trim().isNotEmpty) {
      final base = _flowLyApiBase.trim().replaceFirst(RegExp(r'/+

  Future<List<DeezerTrackData>> fetchChart({int limit = 40}) async {
    final uri = _requestUri('/chart/0/tracks', '/chart', {'limit': '$limit'});
    final response = await http.get(uri).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw DeezerApiException('Deezer HTTP ${response.statusCode}');
    }
    return _parseTrackList(response.body);
  }

  Future<List<DeezerTrackData>> fetchTrackRadio(
    int trackId, {
    int limit = 25,
  }) async {
    final uri = _requestUri(
      '/track/$trackId/radio',
      '/track/$trackId/similar',
      {'limit': '$limit'},
    );
    final response = await http.get(uri).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw DeezerApiException('Deezer HTTP ${response.statusCode}');
    }
    return _parseTrackList(response.body);
  }

  Future<List<DeezerTrackData>> searchTracks(
    String query, {
    int limit = 25,
  }) async {
    final cleanQuery = query.trim();
    if (cleanQuery.isEmpty) return const [];
    final uri = _requestUri(
      '/search',
      '/search',
      {'q': cleanQuery, 'limit': '$limit'},
    );
    final response = await http.get(uri).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw DeezerApiException('Deezer HTTP ${response.statusCode}');
    }
    return _parseTrackList(response.body);
  }

  List<DeezerTrackData> _parseTrackList(String body) {
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) {
      throw const DeezerApiException('Invalid Deezer response');
    }
    final raw = decoded['data'];
    if (raw is! List) return const [];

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
          ? (album['cover_xl'] ?? album['cover_big'] ?? album['cover_medium'] ?? '')
              .toString()
          : '';
      final artistPicture = artist is Map
          ? (artist['picture_xl'] ?? artist['picture_big'] ?? artist['picture_medium'] ?? '')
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

class DeezerApiException implements Exception {
  const DeezerApiException(this.message);

  final String message;

  @override
  String toString() => message;
}
), '');
      return Uri.parse('$base/api/v1$apiPath').replace(queryParameters: query);
    }
    return Uri.parse('$_baseUrl$directPath').replace(queryParameters: query);
  }

  Future<List<DeezerTrackData>> fetchChart({int limit = 40}) async {
    final uri = Uri.parse('$_baseUrl/chart/0/tracks')
        .replace(queryParameters: {'limit': '$limit'});
    final response = await http.get(uri).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw DeezerApiException('Deezer HTTP ${response.statusCode}');
    }
    return _parseTrackList(response.body);
  }

  Future<List<DeezerTrackData>> fetchTrackRadio(
    int trackId, {
    int limit = 25,
  }) async {
    final uri = Uri.parse('$_baseUrl/track/$trackId/radio')
        .replace(queryParameters: {'limit': '$limit'});
    final response = await http.get(uri).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw DeezerApiException('Deezer HTTP ${response.statusCode}');
    }
    return _parseTrackList(response.body);
  }

  Future<List<DeezerTrackData>> searchTracks(
    String query, {
    int limit = 25,
  }) async {
    final cleanQuery = query.trim();
    if (cleanQuery.isEmpty) return const [];
    final uri = Uri.parse('$_baseUrl/search').replace(
      queryParameters: {'q': cleanQuery, 'limit': '$limit'},
    );
    final response = await http.get(uri).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw DeezerApiException('Deezer HTTP ${response.statusCode}');
    }
    return _parseTrackList(response.body);
  }

  List<DeezerTrackData> _parseTrackList(String body) {
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) {
      throw const DeezerApiException('Invalid Deezer response');
    }
    final raw = decoded['data'];
    if (raw is! List) return const [];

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
          ? (album['cover_xl'] ?? album['cover_big'] ?? album['cover_medium'] ?? '')
              .toString()
          : '';
      final artistPicture = artist is Map
          ? (artist['picture_xl'] ?? artist['picture_big'] ?? artist['picture_medium'] ?? '')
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

class DeezerApiException implements Exception {
  const DeezerApiException(this.message);

  final String message;

  @override
  String toString() => message;
}
