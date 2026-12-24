import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../../../features/player/radio_queue.dart';
import '../common/stream_provider.dart';

/// Audius through its official REST API. Disabled without AUDIUS_API_KEY.
class AudiusProvider implements StreamProvider {
  AudiusProvider({
    this.apiKey = const String.fromEnvironment('AUDIUS_API_KEY'),
    http.Client? client,
  }) : _client = client ?? http.Client();

  final String apiKey;
  final http.Client _client;

  @override
  String get name => 'audius';

  @override
  bool get isEnabled => apiKey.isNotEmpty;

  Uri _uri(String path, [Map<String, String> query = const {}]) =>
      Uri.https('api.audius.co', '/v1$path', {...query, 'api_key': apiKey});

  @override
  Future<List<String>> find(TrackQuery query) async {
    if (!isEnabled) return const [];
    try {
      final artist = primaryArtist(query.artist);
      final response = await _client
          .get(_uri('/tracks/search', {'query': '$artist ${query.title}'}))
          .timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) return const [];
      final rows = (jsonDecode(utf8.decode(response.bodyBytes))
          as Map<String, dynamic>)['data'] as List;
      final wantedTitle = normalizeTrackText(query.title);
      final wantedArtist = normalizeTrackText(artist);
      final ids = <String>[];
      for (final row in rows.whereType<Map>()) {
        final user = row['user'];
        final duration = row['duration'];
        if (user is! Map || duration is! num) continue;
        if (row['is_streamable'] == false) continue;
        // Anyone can upload to Audius: require the same title, the artist's
        // own account and a close duration, so covers and remixes are left out.
        if (normalizeTrackText('${row['title']}') != wantedTitle) continue;
        if (normalizeTrackText('${user['name']}') != wantedArtist) continue;
        if (query.duration != Duration.zero &&
            (duration - query.duration.inSeconds).abs() > 5) {
          continue;
        }
        ids.add('${row['id']}');
      }
      return ids;
    } catch (_) {
      return const [];
    }
  }

  @override
  String streamUrl(String id) => _uri('/tracks/$id/stream').toString();
}
