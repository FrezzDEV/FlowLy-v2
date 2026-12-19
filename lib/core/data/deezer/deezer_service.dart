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
    required this.previewUrl,
    required this.link,
  });

  final int id;
  final String title;
  final String artist;
  final String album;
  final int durationSeconds;
  final String albumCoverUrl;
  final String previewUrl;
  final String link;
}

class DeezerService {
  DeezerService._();
  static final DeezerService instance = DeezerService._();
  static const _baseUrl = 'https://api.deezer.com';

  Future<List<DeezerTrackData>> fetchChart({int limit = 30}) async {
    final uri = Uri.parse('$_baseUrl/chart/0/tracks')
        .replace(queryParameters: {'limit': '$limit'});
    final response = await http.get(uri).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw DeezerApiException('Deezer HTTP ${response.statusCode}');
    }
    return _parseTrackList(response.body);
  }

  Future<List<DeezerTrackData>> searchTracks(String query, {int limit = 25}) async {
    if (query.trim().isEmpty) return const [];
    final uri = Uri.parse('$_baseUrl/search').replace(
      queryParameters: {'q': query.trim(), 'limit': '$limit'},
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
      return DeezerTrackData(
        id: item['id'] is int ? item['id'] as int : 0,
        title: item['title']?.toString() ?? 'Unknown track',
        artist: artist is Map ? artist['name']?.toString() ?? 'Unknown Artist' : 'Unknown Artist',
        album: album is Map ? album['title']?.toString() ?? 'Single' : 'Single',
        durationSeconds: item['duration'] is int ? item['duration'] as int : 0,
        albumCoverUrl: album is Map
            ? (album['cover_xl'] ?? album['cover_big'] ?? album['cover_medium'] ?? '').toString()
            : '',
        previewUrl: item['preview']?.toString() ?? '',
        link: item['link']?.toString() ?? '',
      );
    }).toList(growable: false);
  }
}

class DeezerApiException implements Exception {
  const DeezerApiException(this.message);
  final String message;
  @override
  String toString() => message;
}
