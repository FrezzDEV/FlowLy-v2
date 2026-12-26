import 'package:flutter/services.dart';

import '../../settings/playback_settings.dart';

typedef YoutubeItem = ({
  String videoId,
  String title,
  String uploader,
  int duration,
  String thumbnail,
});
typedef YoutubePlaylist = ({String title, List<YoutubeItem> tracks});

class ResolvedAudioStream {
  const ResolvedAudioStream({required this.url, required this.extension});

  final String url;
  final String extension;
}

class NewPipeStreamService {
  NewPipeStreamService._();
  static final instance = NewPipeStreamService._();
  static const MethodChannel _channel =
      MethodChannel('com.frezzdev.flowly/newpipe');

  Future<ResolvedAudioStream> resolveAudioStream(String videoId) async {
    final quality = await PlaybackSettings.instance.streamQuality();
    final result = await _channel.invokeMapMethod<String, dynamic>(
      'resolveAudioStream',
      <String, dynamic>{'videoId': videoId, 'quality': quality.name},
    ).timeout(
      const Duration(seconds: 25),
      onTimeout: () => throw PlatformException(
        code: 'NEWPIPE_TIMEOUT',
        message: 'NewPipe did not resolve an audio stream within 25 seconds.',
      ),
    );
    final url = result?['url']?.toString();
    final uri = url == null ? null : Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      throw PlatformException(
        code: 'INVALID_STREAM_URL',
        message: 'NewPipe Extractor returned an invalid HTTPS audio URL.',
      );
    }

    final format = (result?['format'] ?? '').toString().toLowerCase();
    final extension = switch (format) {
      'm4a' || 'mp4' => 'm4a',
      'webm' || 'webma' || 'opus' || 'webma_opus' => 'webm',
      'mp3' => 'mp3',
      'ogg' => 'ogg',
      _ => throw PlatformException(
          code: 'UNSUPPORTED_AUDIO_FORMAT',
          message: 'NewPipe returned an unsupported audio format.',
        ),
    };
    return ResolvedAudioStream(url: uri.toString(), extension: extension);
  }

  /// A public or unlisted YouTube / YouTube Music playlist.
  Future<YoutubePlaylist> fetchPlaylist(String playlistId,
      {int limit = 500}) async {
    final result = await _channel.invokeMapMethod<String, dynamic>(
      'fetchPlaylist',
      <String, dynamic>{'playlistId': playlistId, 'limit': limit},
    ).timeout(const Duration(seconds: 90));
    final rows = result?['tracks'];
    return (
      title: (result?['title'] ?? 'YouTube Music').toString(),
      tracks: [
        if (rows is List)
          for (final row in rows.whereType<Map>())
            (
              videoId: (row['videoId'] ?? '').toString(),
              title: (row['title'] ?? '').toString(),
              uploader: (row['uploader'] ?? '').toString(),
              duration: row['duration'] is num
                  ? (row['duration'] as num).toInt().clamp(0, 86400)
                  : 0,
              thumbnail: (row['thumbnail'] ?? '').toString(),
            ),
      ],
    );
  }

  /// Songs from YouTube Music's own search.
  Future<List<YoutubeItem>> searchMusic(String query) async {
    final rows = await _channel.invokeListMethod<dynamic>(
      'searchMusic',
      <String, dynamic>{'query': query},
    ).timeout(const Duration(seconds: 15));
    return [
      for (final row in (rows ?? const []).whereType<Map>())
        (
          videoId: (row['videoId'] ?? '').toString(),
          title: (row['title'] ?? '').toString(),
          uploader: (row['uploader'] ?? '').toString(),
          duration: row['duration'] is num ? (row['duration'] as num).toInt() : 0,
          thumbnail: (row['thumbnail'] ?? '').toString(),
        ),
    ];
  }

  Future<String> resolveAudioUrl(String videoId) async =>
      (await resolveAudioStream(videoId)).url;
}
