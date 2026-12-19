import 'package:flutter/services.dart';

class NewPipeStreamService {
  NewPipeStreamService._();
  static final instance = NewPipeStreamService._();
  static const MethodChannel _channel =
      MethodChannel('com.frezzdev.flowly/newpipe');

  Future<String> resolveAudioUrl(String videoId) async {
    final result = await _channel.invokeMapMethod<String, dynamic>(
      'resolveAudioStream',
      <String, dynamic>{'videoId': videoId},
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
    return uri.toString();
  }
}
