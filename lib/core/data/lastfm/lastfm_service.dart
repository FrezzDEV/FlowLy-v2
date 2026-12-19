import 'dart:convert';
import 'package:http/http.dart' as http;

class LastFmTrack {
  const LastFmTrack({required this.name, required this.artist, required this.match, required this.listeners});
  final String name;
  final String artist;
  final double match;
  final int listeners;
}

class LastFmTag {
  const LastFmTag(this.name, this.count);
  final String name;
  final int count;
}

class LastFmService {
  LastFmService._();
  static final instance = LastFmService._();
  static const _apiKey = String.fromEnvironment('LASTFM_API_KEY');
  static const _base = 'https://ws.audioscrobbler.com/2.0/';

  bool get isConfigured => _apiKey.isNotEmpty;

  Future<Map<String, dynamic>> _request(String method, Map<String, String> params) async {
    if (!isConfigured) return const {};
    final uri = Uri.parse(_base).replace(queryParameters: {
      'method': method, 'api_key': _apiKey, 'format': 'json', ...params,
    });
    final response = await http.get(uri).timeout(const Duration(seconds: 12));
    if (response.statusCode != 200) throw Exception('Last.fm HTTP ${response.statusCode}');
    final data = jsonDecode(response.body);
    if (data is! Map<String, dynamic> || data.containsKey('error')) return const {};
    return data;
  }

  Future<List<LastFmTrack>> similarTracks(String artist, String track, {int limit = 20}) async {
    final data = await _request('track.getSimilar', {
      'artist': artist, 'track': track, 'limit': '$limit',
    });
    final raw = (data['similartracks'] as Map?)?['track'];
    if (raw is! List) return const [];
    return raw.whereType<Map>().map((item) {
      final artistData = item['artist'];
      return LastFmTrack(
        name: (item['name'] ?? '').toString(),
        artist: artistData is Map ? (artistData['name'] ?? '').toString() : '',
        match: double.tryParse('${item['match'] ?? 0}') ?? 0,
        listeners: int.tryParse('${item['listeners'] ?? 0}') ?? 0,
      );
    }).where((item) => item.name.isNotEmpty && item.artist.isNotEmpty).toList();
  }

  Future<List<LastFmTag>> trackTags(String artist, String track) async {
    final data = await _request('track.getTopTags', {'artist': artist, 'track': track});
    final raw = (data['toptags'] as Map?)?['tag'];
    if (raw is! List) return const [];
    return raw.whereType<Map>().map((item) => LastFmTag(
      (item['name'] ?? '').toString(),
      int.tryParse('${item['count'] ?? 0}') ?? 0,
    )).where((tag) => tag.name.isNotEmpty).toList();
  }
}
