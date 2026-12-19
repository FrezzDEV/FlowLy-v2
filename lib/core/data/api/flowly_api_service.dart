import 'dart:convert';

import 'package:http/http.dart' as http;

/// Thin client for the FlowLy API. The API returns YouTube IDs, never audio URLs.
class FlowLyApiService {
  FlowLyApiService._();
  static final instance = FlowLyApiService._();

  static const baseUrl = String.fromEnvironment('FLOWLY_API_BASE_URL');
  final Map<int, Future<Map<String, dynamic>>> _similarRequests = {};
  final Map<int, DateTime> _similarFetchedAt = {};
  bool get isConfigured => baseUrl.trim().isNotEmpty;

  Uri _uri(String path, [Map<String, String>? query]) {
    final base = baseUrl.trim().replaceFirst(RegExp(r'/+$'), '');
    return Uri.parse('$base/api/v1$path').replace(queryParameters: query);
  }

  Future<Map<String, dynamic>> fetchSimilarData(int deezerId) {
    if (!isConfigured) {
      throw StateError('FLOWLY_API_BASE_URL is not configured');
    }
    final fetchedAt = _similarFetchedAt[deezerId];
    if (fetchedAt != null &&
        DateTime.now().difference(fetchedAt) >= const Duration(minutes: 15)) {
      _similarRequests.remove(deezerId);
      _similarFetchedAt.remove(deezerId);
    }

    return _similarRequests.putIfAbsent(deezerId, () async {
      try {
        final response = await http
            .get(_uri('/track/$deezerId/similar'))
            .timeout(const Duration(seconds: 20));
        if (response.statusCode != 200) {
          throw FlowLyApiException('FlowLy API HTTP ${response.statusCode}');
        }
        final data = jsonDecode(response.body);
        if (data is! Map<String, dynamic> ||
            data['data'] is! List ||
            data['tags'] is! List) {
          throw const FlowLyApiException('Invalid similar-tracks response');
        }
        _similarFetchedAt[deezerId] = DateTime.now();
        return data;
      } catch (_) {
        _similarRequests.remove(deezerId);
        _similarFetchedAt.remove(deezerId);
        rethrow;
      }
    });
  }

  Future<void> recordPlay(int deezerId) async {
    if (!isConfigured) return;
    final response = await http
        .post(_uri('/plays/$deezerId'))
        .timeout(const Duration(seconds: 12));
    if (response.statusCode != 202 && response.statusCode != 200) {
      throw FlowLyApiException('FlowLy API play event HTTP ${response.statusCode}');
    }
  }

  Future<List<Map<String, dynamic>>> fetchPopularTracks({
    int limit = 20,
    int days = 30,
  }) async {
    if (!isConfigured) return const <Map<String, dynamic>>[];
    final response = await http
        .get(_uri('/chart/popular', {
          'limit': '$limit',
          'days': '$days',
        }))
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw FlowLyApiException('FlowLy API popular chart HTTP ${response.statusCode}');
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic> || decoded['data'] is! List) {
      throw const FlowLyApiException('Invalid popular chart response');
    }
    return (decoded['data'] as List)
        .whereType<Map<String, dynamic>>()
        .toList(growable: false);
  }

  Future<String> resolveYouTubeVideoId(int deezerId, {bool refresh = false}) async {
    if (!isConfigured) {
      throw StateError('FLOWLY_API_BASE_URL is not configured');
    }
    final response = await http.get(_uri(
      '/track/$deezerId/stream',
      refresh ? {'refresh': 'true'} : null,
    ))
        .timeout(const Duration(seconds: 70));
    if (response.statusCode != 200) {
      throw FlowLyApiException(
        'FlowLy API HTTP ${response.statusCode}',
      );
    }
    final data = jsonDecode(response.body);
    if (data is! Map<String, dynamic>) {
      throw const FlowLyApiException('Invalid stream-ID response');
    }
    final videoId = data['yt_video_id']?.toString();
    if (videoId == null || !RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(videoId)) {
      throw const FlowLyApiException('API did not return a valid yt_video_id');
    }
    return videoId;
  }
}

class FlowLyApiException implements Exception {
  const FlowLyApiException(this.message);
  final String message;
  @override
  String toString() => message;
}
