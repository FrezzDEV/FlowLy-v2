import 'dart:convert';

import 'package:http/http.dart' as http;

class LyricsLine {
  const LyricsLine(this.time, this.text);
  final Duration time;
  final String text;
}

class TrackLyrics {
  const TrackLyrics({required this.plain, required this.synced});
  final String? plain;
  final List<LyricsLine> synced;
  bool get hasLyrics => (plain?.trim().isNotEmpty ?? false) || synced.isNotEmpty;
}

class LrclibService {
  LrclibService._();
  static final instance = LrclibService._();

  final Map<String, TrackLyrics?> _cache = <String, TrackLyrics?>{};
  final Map<String, Future<TrackLyrics?>> _inFlight = <String, Future<TrackLyrics?>>{};

  TrackLyrics? _parseLyrics(String? plain, String? lrc) {
    final lines = <LyricsLine>[];
    if (lrc != null) {
      final pattern = RegExp(r'\[(\d{1,3}):(\d{2})(?:\.(\d{1,3}))?\]');
      for (final row in lrc.split(RegExp(r'\r?\n'))) {
        final matches = pattern.allMatches(row).toList(growable: false);
        if (matches.isEmpty) continue;
        final text = row.substring(matches.last.end).trim();
        for (final match in matches) {
          final fraction = (match.group(3) ?? '0').padRight(3, '0');
          final time = Duration(
            minutes: int.parse(match.group(1)!),
            seconds: int.parse(match.group(2)!),
            milliseconds: int.parse(fraction.substring(0, 3)),
          );
          lines.add(LyricsLine(time, text));
        }
      }
    }
    lines.sort((a, b) => a.time.compareTo(b.time));
    final result = TrackLyrics(plain: plain, synced: List.unmodifiable(lines));
    return result.hasLyrics ? result : null;
  }

  String _cacheKey({
    int? deezerId,
    required String title,
    required String artist,
    required String album,
    required Duration duration,
  }) => deezerId != null
      ? 'deezer:$deezerId'
      : '${title.trim().toLowerCase()}|${artist.trim().toLowerCase()}|${album.trim().toLowerCase()}|${duration.inSeconds}';


  Future<List<Map<String, dynamic>>> search(String query, {int limit = 20}) async {
    final clean = query.trim();
    if (clean.isEmpty) return const [];
    final uri = Uri.https('lrclib.net', '/api/search', {'q': clean});
    final response = await http.get(uri, headers: {
      'User-Agent': 'FlowLy/0.1.0 (https://github.com/FrezzDEV/FlowLy-v2)',
    }).timeout(const Duration(seconds: 12));
    if (response.statusCode != 200) {
      throw Exception('LRCLIB search HTTP ${response.statusCode}');
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! List) return const [];
    return decoded.whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .take(limit)
        .toList(growable: false);
  }

  Future<TrackLyrics?> fetch({
    int? deezerId,
    required String title,
    required String artist,
    required String album,
    required Duration duration,
  }) async {
    final key = _cacheKey(
      deezerId: deezerId,
      title: title,
      artist: artist,
      album: album,
      duration: duration,
    );
    if (_cache.containsKey(key)) return _cache[key];
    final pending = _inFlight[key];
    if (pending != null) return pending;

    final request = _fetchUncached(
      deezerId: deezerId,
      title: title,
      artist: artist,
      album: album,
      duration: duration,
    );
    _inFlight[key] = request;
    try {
      final result = await request;
      _cache[key] = result;
      if (_cache.length > 160) _cache.remove(_cache.keys.first);
      return result;
    } finally {
      _inFlight.remove(key);
    }
  }

  Future<TrackLyrics?> _fetchUncached({
    int? deezerId,
    required String title,
    required String artist,
    required String album,
    required Duration duration,
  }) async {
    if (title.trim().isEmpty || artist.trim().isEmpty) return null;

    final apiBase = const String.fromEnvironment('FLOWLY_API_BASE_URL').trim();
    if (apiBase.isNotEmpty && deezerId != null) {
      final base = apiBase.replaceFirst(RegExp(r'/+$'), '');
      try {
        final response = await http
            .get(Uri.parse('$base/api/v1/track/$deezerId/lyrics'))
            .timeout(const Duration(seconds: 8));
        if (response.statusCode == 200) {
          final data = jsonDecode(response.body);
          if (data is Map<String, dynamic>) {
            return _parseLyrics(
              data['plain_lyrics'] is String ? data['plain_lyrics'] as String : null,
              data['synced_lyrics'] is String ? data['synced_lyrics'] as String : null,
            );
          }
        }
        // A cached API miss or sleeping Render instance must not block LRCLIB.
      } catch (_) {
        // Use LRCLIB directly if the API is unavailable.
      }
    }

    final uri = Uri.https('lrclib.net', '/api/get', {
      'track_name': title,
      'artist_name': artist,
      if (album.trim().isNotEmpty) 'album_name': album,
      if (duration.inSeconds > 0) 'duration': '${duration.inSeconds}',
    });
    final response = await http.get(uri, headers: {
      'User-Agent': 'FlowLy/0.1.0 (https://github.com/FrezzDEV/FlowLy-v2)',
    }).timeout(const Duration(seconds: 12));
    if (response.statusCode == 404) return null;
    if (response.statusCode == 429) {
      throw Exception('LRCLIB: превышен лимит запросов');
    }
    if (response.statusCode != 200) {
      throw Exception('LRCLIB HTTP ${response.statusCode}');
    }
    final data = jsonDecode(response.body);
    if (data is! Map<String, dynamic>) return null;
    return _parseLyrics(
      data['plainLyrics'] as String?,
      data['syncedLyrics'] as String?,
    );
  }
}
