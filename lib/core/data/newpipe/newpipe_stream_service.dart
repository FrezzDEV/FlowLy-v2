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
    );
    final url = result?['url']?.toString();
    final uri = url == null ? null : Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      throw const PlatformException(
        code: 'INVALID_STREAM_URL',
        message: 'NewPipe Extractor returned an invalid HTTPS audio URL.',
      );
    }
    return uri.toString();
  }
}
