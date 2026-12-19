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

  TrackLyrics? _parseLyrics(String? plain, String? lrc) {
    final lines = <LyricsLine>[];
    if (lrc != null) {
      final pattern = RegExp(r'\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\](.*)');
      for (final row in lrc.split(RegExp(r'\r?\n'))) {
        final match = pattern.firstMatch(row);
        if (match == null) continue;
        final fraction = (match.group(3) ?? '0').padRight(3, '0');
        lines.add(LyricsLine(Duration(minutes: int.parse(match.group(1)!), seconds: int.parse(match.group(2)!), milliseconds: int.parse(fraction.substring(0, 3))), match.group(4)!.trim()));
      }
    }
    lines.sort((a, b) => a.time.compareTo(b.time));
    final result = TrackLyrics(plain: plain, synced: List.unmodifiable(lines));
    return result.hasLyrics ? result : null;
  }

  Future<TrackLyrics?> fetch({
    int? deezerId,
    required String title,
    required String artist,
    required String album,
    required Duration duration,
  }) async {
    if (title.trim().isEmpty || artist.trim().isEmpty) return null;
    final apiBase = const String.fromEnvironment('FLOWLY_API_BASE_URL').trim();
    if (apiBase.isNotEmpty && deezerId != null) {
      final base = apiBase.replaceFirst(RegExp(r'/+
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
    return _parseLyrics(data['plainLyrics'] as String?, data['syncedLyrics'] as String?);
  }
}
), '');
      final response = await http.get(Uri.parse('$base/api/v1/track/$deezerId/lyrics')).timeout(const Duration(seconds: 15));
      if (response.statusCode == 404) return null;
      if (response.statusCode != 200) throw Exception('FlowLy API HTTP ${response.statusCode}');
      final data = jsonDecode(response.body);
      if (data is! Map<String, dynamic>) return null;
      return _parseLyrics(data['plain_lyrics'] as String?, data['synced_lyrics'] as String?);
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
    final plain = data['plainLyrics'] as String?;
    final lrc = data['syncedLyrics'] as String?;
    final lines = <LyricsLine>[];
    if (lrc != null) {
      final pattern = RegExp(r'\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\](.*)');
      for (final row in lrc.split(RegExp(r'\r?\n'))) {
        final match = pattern.firstMatch(row);
        if (match == null) continue;
        final fraction = (match.group(3) ?? '0').padRight(3, '0');
        final millis = int.parse(fraction.substring(0, 3));
        final time = Duration(
          minutes: int.parse(match.group(1)!),
          seconds: int.parse(match.group(2)!),
          milliseconds: millis,
        );
        lines.add(LyricsLine(time, match.group(4)!.trim()));
      }
    }
    lines.sort((a, b) => a.time.compareTo(b.time));
    final result = TrackLyrics(
      plain: plain,
      synced: List.unmodifiable(lines),
    );
    return result.hasLyrics ? result : null;
  }
}
