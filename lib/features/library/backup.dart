import 'dart:convert';

/// The backup file: playlists and taste, without downloaded audio, which only
/// exists on the phone that saved it.
class Backup {
  const Backup({
    this.playlists = const <Map<String, dynamic>>[],
    this.artists = const <String>[],
    this.excludedTags = const <String>[],
    this.settings = const <String, dynamic>{},
  });

  final List<Map<String, dynamic>> playlists;
  final List<String> artists;
  final List<String> excludedTags;
  final Map<String, dynamic> settings;

  String encode(DateTime now) => jsonEncode({
        'app': 'flowly',
        'version': 1,
        'createdAt': now.toIso8601String(),
        'playlists': playlists,
        'favoriteArtists': artists,
        'excludedTags': excludedTags,
        'settings': settings,
      });

  /// Throws a [FormatException] with a message for the user.
  static Backup decode(String text) {
    Object? data;
    try {
      data = jsonDecode(text);
    } on FormatException {
      data = null;
    }
    if (data is! Map || data['app'] != 'flowly' || data['version'] != 1) {
      throw const FormatException('Это не резервная копия FlowLy.');
    }
    List<String> strings(Object? value) =>
        value is List ? value.whereType<String>().toList() : <String>[];
    final playlists = data['playlists'];
    final settings = data['settings'];
    return Backup(
      playlists: [
        if (playlists is List)
          for (final item in playlists.whereType<Map>())
            if (item['id'] is String &&
                item['name'] is String &&
                item['tracks'] is List)
              Map<String, dynamic>.from(item),
      ],
      artists: strings(data['favoriteArtists']),
      excludedTags: strings(data['excludedTags']),
      settings: settings is Map
          ? Map<String, dynamic>.from(settings)
          : const <String, dynamic>{},
    );
  }
}
