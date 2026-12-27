import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

class LyricsSyllable {
  const LyricsSyllable(this.start, this.end, this.text);
  final Duration start;
  final Duration end;
  final String text;
}

class LyricsLine {
  const LyricsLine(this.time, this.text, {this.syllables = const []});
  final Duration time;
  final String text;
  final List<LyricsSyllable> syllables;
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
    lines.removeWhere((line) => line.text.trim().isEmpty);
    lines.sort((a, b) => a.time.compareTo(b.time));
    final normalized = <LyricsLine>[];
    for (final line in lines) {
      if (normalized.isNotEmpty &&
          normalized.last.time == line.time) {
        // For duplicate timestamps keep the last non-empty lyric payload.
        normalized[normalized.length - 1] = line;
      } else {
        normalized.add(line);
      }
    }
    final result = TrackLyrics(plain: plain, synced: List.unmodifiable(normalized));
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

    final request = _read(key).then((saved) async => saved ??
        await _fetchUncached(
          deezerId: deezerId,
          title: title,
          artist: artist,
          album: album,
          duration: duration,
        ));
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

  /// Saves the text on the phone, for a downloaded track.
  Future<void> keep({
    int? deezerId,
    required String title,
    required String artist,
    required String album,
    required Duration duration,
  }) async {
    try {
      final lyrics = await fetch(
        deezerId: deezerId,
        title: title,
        artist: artist,
        album: album,
        duration: duration,
      );
      if (lyrics == null) return;
      final file = await _file(_cacheKey(
        deezerId: deezerId,
        title: title,
        artist: artist,
        album: album,
        duration: duration,
      ));
      await file.parent.create(recursive: true);
      await file.writeAsString(encodeLyrics(lyrics));
    } catch (_) {
      // Tried again the next time the track is played.
    }
  }

  @visibleForTesting
  Directory? debugDirectory;

  @visibleForTesting
  void debugForget() => _cache.clear();

  Future<File> _file(String key) async {
    final root = debugDirectory ??
        Directory(
            '${(await getApplicationSupportDirectory()).path}/FlowLy/lyrics');
    // A short stable name: titles can be longer than a file name may be.
    var hash = 0x811c9dc5;
    for (final byte in utf8.encode(key)) {
      hash = ((hash ^ byte) * 0x01000193) & 0xffffffff;
    }
    return File('${root.path}/${hash.toRadixString(16)}_${key.length}.json');
  }

  Future<TrackLyrics?> _read(String key) async {
    try {
      final file = await _file(key);
      if (!await file.exists()) return null;
      return decodeLyrics(await file.readAsString());
    } catch (_) {
      return null;
    }
  }

  Duration? _parseTtmlTime(String? value) {
    if (value == null || value.isEmpty) return null;
    final parts = value.split(':');
    double seconds;
    if (parts.length == 3) {
      seconds = int.parse(parts[0]) * 3600 +
          int.parse(parts[1]) * 60 + double.parse(parts[2]);
    } else if (parts.length == 2) {
      seconds = int.parse(parts[0]) * 60 + double.parse(parts[1]);
    } else {
      seconds = double.parse(parts[0]);
    }
    return Duration(milliseconds: (seconds * 1000).round());
  }

  String _decodeXmlText(String value) => value
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'");

  TrackLyrics? _parseTtml(String raw) {
    final lines = <LyricsLine>[];
    final paragraphPattern = RegExp(r'<p\b([^>]*)>([\s\S]*?)</p>');
    final attributePattern = RegExp(r'([\w:-]+)="([^"]*)"');
    final spanPattern = RegExp(r'<span\b([^>]*)>([\s\S]*?)</span>');
    for (final paragraph in paragraphPattern.allMatches(raw)) {
      final pAttrs = <String, String>{
        for (final match in attributePattern.allMatches(paragraph.group(1)!))
          match.group(1)!: match.group(2)!,
      };
      final syllables = <LyricsSyllable>[];
      for (final span in spanPattern.allMatches(paragraph.group(2)!)) {
        final attrs = <String, String>{
          for (final match in attributePattern.allMatches(span.group(1)!))
            match.group(1)!: match.group(2)!,
        };
        final start = _parseTtmlTime(attrs['begin']);
        final end = _parseTtmlTime(attrs['end']);
        if (start == null || end == null || end <= start) continue;
        final text = _decodeXmlText(
          span.group(2)!.replaceAll(RegExp(r'<[^>]+>'), ''),
        );
        if (text.isEmpty) continue;
        syllables.add(LyricsSyllable(start, end, text));
      }
      if (syllables.isEmpty) continue;
      syllables.sort((a, b) => a.start.compareTo(b.start));
      final start = _parseTtmlTime(pAttrs['begin']) ?? syllables.first.start;
      lines.add(LyricsLine(
        start,
        syllables.map((item) => item.text).join(),
        syllables: List.unmodifiable(syllables),
      ));
    }
    lines.sort((a, b) => a.time.compareTo(b.time));
    return lines.isEmpty
        ? null
        : TrackLyrics(plain: null, synced: List.unmodifiable(lines));
  }

  Future<TrackLyrics?> _fetchUncached({
    int? deezerId,
    required String title,
    required String artist,
    required String album,
    required Duration duration,
  }) async {
    if (title.trim().isEmpty || artist.trim().isEmpty) return null;

    // Prefer real syllable timing. Cached Better Lyrics responses need no API key.
    // A miss or upstream failure falls through to line-synced LRC.
    try {
      final response = await http.get(
        Uri.https('api.betterlyrics.org', '/getLyrics', {
          's': title,
          'a': artist,
          'al': album,
          'd': '${duration.inSeconds}',
        }),
        headers: {
          'User-Agent': 'FlowLy/0.1.0 (https://github.com/FrezzDEV/FlowLy-v2)',
        },
      ).timeout(const Duration(seconds: 7));
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data is Map<String, dynamic> && data['ttml'] is String) {
          final timed = _parseTtml(data['ttml'] as String);
          if (timed != null) return timed;
        }
      }
    } catch (_) {
      // Word/syllable sync is optional; keep LRCLIB as the reliable fallback.
    }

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
    if (response.statusCode == 404) {
      return _fetchByLooseMatch(title, artist, duration);
    }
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
        ) ??
        await _fetchByLooseMatch(title, artist, duration);
  }

  /// The exact lookup misses when the title carries "(feat. …)" or the artist
  /// line lists several people, so search again with the bare names.
  Future<TrackLyrics?> _fetchByLooseMatch(
    String title,
    String artist,
    Duration duration,
  ) async {
    final uri = Uri.https('lrclib.net', '/api/search', {
      'track_name': lyricsSearchTitle(title),
      'artist_name': lyricsSearchArtist(artist),
    });
    final response = await http.get(uri, headers: {
      'User-Agent': 'FlowLy/0.1.0 (https://github.com/FrezzDEV/FlowLy-v2)',
    }).timeout(const Duration(seconds: 12));
    if (response.statusCode != 200) return null;
    final data = jsonDecode(response.body);
    if (data is! List) return null;
    final best = pickLyricsMatch(data.whereType<Map>(), duration);
    if (best == null) return null;
    return _parseLyrics(
      best['plainLyrics'] as String?,
      best['syncedLyrics'] as String?,
    );
  }
}

String lyricsSearchTitle(String title) {
  final clean = title
      .replaceAll(
        RegExp(
          r'\s*[\(\[][^\)\]]*\b(feat|ft|prod|official|video|audio|lyric|remaster|клип|премьера)[^\)\]]*[\)\]]',
          caseSensitive: false,
        ),
        '',
      )
      .replaceAll(RegExp(r'\s+(feat\.|ft\.|prod\. by)\s.*$', caseSensitive: false), '')
      .trim();
  return clean.isEmpty ? title : clean;
}

String lyricsSearchArtist(String artist) => artist
    .split(RegExp(r',|;|\s+(feat\.?|ft\.)\s+', caseSensitive: false))
    .first
    .trim();

/// The closest result by length, preferring synced text. A length more than
/// five seconds off is another version, whose lines would not line up.
Map<dynamic, dynamic>? pickLyricsMatch(
  Iterable<Map<dynamic, dynamic>> rows,
  Duration duration,
) {
  Map<dynamic, dynamic>? best;
  var bestScore = double.infinity;
  for (final row in rows) {
    final synced = '${row['syncedLyrics'] ?? ''}'.trim().isNotEmpty;
    if (!synced && '${row['plainLyrics'] ?? ''}'.trim().isEmpty) continue;
    final length = row['duration'];
    var off = 0.0;
    if (duration.inSeconds > 0 && length is num) {
      off = (length - duration.inSeconds).abs().toDouble();
      if (off > 5) continue;
    }
    final score = off + (synced ? 0 : 100);
    if (score < bestScore) {
      best = row;
      bestScore = score;
    }
  }
  return best;
}

String encodeLyrics(TrackLyrics lyrics) => jsonEncode({
      'plain': lyrics.plain,
      'synced': [
        for (final line in lyrics.synced)
          {
            't': line.time.inMilliseconds,
            'x': line.text,
            's': [
              for (final part in line.syllables)
                [
                  part.start.inMilliseconds,
                  part.end.inMilliseconds,
                  part.text,
                ],
            ],
          },
      ],
    });

TrackLyrics decodeLyrics(String text) {
  final data = jsonDecode(text) as Map<String, dynamic>;
  Duration ms(dynamic value) => Duration(milliseconds: (value as num).toInt());
  return TrackLyrics(
    plain: data['plain'] as String?,
    synced: [
      for (final line in data['synced'] as List)
        LyricsLine(
          ms(line['t']),
          line['x'] as String,
          syllables: [
            for (final part in line['s'] as List)
              LyricsSyllable(ms(part[0]), ms(part[1]), part[2] as String),
          ],
        ),
    ],
  );
}
