import 'package:flutter/material.dart';

import '../../core/data/deezer/deezer_service.dart';
import '../../core/data/newpipe/newpipe_stream_service.dart';
import '../library/playlist_import.dart';
import 'favorite_artists.dart';
import 'player_controller.dart';
import 'radio_queue.dart';

enum TrackVersion {
  original('Оригинал'),
  remix('Remix'),
  remastered('Remastered'),
  live('Live'),
  acoustic('Acoustic'),
  instrumental('Instrumental');

  const TrackVersion(this.label);
  final String label;
}

final Map<TrackVersion, RegExp> _marks = {
  TrackVersion.instrumental:
      RegExp(r'\b(instrumental|инструментал\w*|минус)\b', caseSensitive: false),
  TrackVersion.acoustic:
      RegExp(r'\b(acoustic|unplugged|акустик\w*)', caseSensitive: false),
  TrackVersion.remix: RegExp(r'\b(remix|mix\)|ремикс)', caseSensitive: false),
  TrackVersion.live: RegExp(r'([\(\[\-–]\s*live\b|\blive (at|from)\b|концерт)',
      caseSensitive: false),
  TrackVersion.remastered:
      RegExp(r'\b(remaster(ed)?|ремастер)', caseSensitive: false),
};

TrackVersion versionOf(String title) {
  for (final entry in _marks.entries) {
    if (entry.value.hasMatch(title)) return entry.key;
  }
  return TrackVersion.original;
}

/// The title without the part that names a version.
String baseTitle(String title) {
  final clean = title
      .replaceAll(RegExp(r'\s*[\(\[][^\)\]]*[\)\]]'), '')
      .replaceAll(
          RegExp(
              r'\s+[-–—]\s+.*\b(remix|remaster(ed)?|live|acoustic|instrumental|version|mix|edit)\b.*$',
              caseSensitive: false),
          '')
      .trim();
  return clean.isEmpty ? title : clean;
}

/// The other recordings of the song among [rows], one list for each kind.
Map<TrackVersion, List<PlayerTrack>> groupVersions(
  PlayerTrack wanted,
  Iterable<PlayerTrack> rows,
) {
  final title = normalizeTrackText(baseTitle(wanted.title));
  final artist = primaryArtist(wanted.artist);
  final result = <TrackVersion, List<PlayerTrack>>{};
  final seen = <String>{};
  for (final track in [wanted, ...rows]) {
    if (normalizeTrackText(baseTitle(track.title)) != title) continue;
    if (!creditsArtist(track.artist, artist)) continue;
    if (!seen.add('${track.title.toLowerCase()}|${track.duration.inSeconds}')) {
      continue;
    }
    result.putIfAbsent(versionOf(track.title), () => []).add(track);
  }
  return result;
}

/// A YouTube Music search row as a track. Its title is the song's name, so it
/// is split at a dash only when what stands before the dash is the artist.
PlayerTrack? versionFromYoutube(YoutubeItem item, String artist) {
  if (item.videoId.length != 11 || item.title.isEmpty) return null;
  final split = youtubeEntry(item.title, item.uploader);
  final named = creditsArtist(split.artist, artist);
  final channel = youtubeEntry('', item.uploader).artist;
  return PlayerTrack(
    title: named ? split.title : item.title,
    artist: named ? split.artist : channel,
    color: const Color(0xFF343943),
    icon: Icons.music_note_rounded,
    duration: Duration(seconds: item.duration),
    // Google's image links carry their size; ask for a sharp one.
    imageUrl: item.thumbnail.isEmpty
        ? null
        : item.thumbnail
            .replaceFirst(RegExp(r'=w\d+-h\d+'), '=w544-h544'),
    videoId: item.videoId,
  );
}

/// Recordings of the song found by YouTube Music; Deezer when it is silent.
Future<List<PlayerTrack>> _findVersions(PlayerTrack track) async {
  final artist = primaryArtist(track.artist);
  final query = '$artist ${baseTitle(track.title)}';
  final answers = await Future.wait([
    for (final kind in ['', ' remix', ' live', ' acoustic', ' instrumental'])
      NewPipeStreamService.instance
          .searchMusic('$query$kind')
          .catchError((Object _) => <YoutubeItem>[]),
  ]);
  final found = <PlayerTrack>[];
  final seen = <String>{};
  for (final item in answers.expand((rows) => rows)) {
    final version = versionFromYoutube(item, artist);
    if (version != null && seen.add(item.videoId)) found.add(version);
  }
  if (groupVersions(track, found).values.expand((rows) => rows).length > 1) {
    return found;
  }
  final rows = await DeezerService.instance.searchTracks(query, limit: 50);
  return [
    ...found,
    ...rows.map(PlayerController.instance.trackFromDeezer),
  ];
}

Future<void> showVersionsSheet(BuildContext context, PlayerTrack track) {
  final rows = _findVersions(track);
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: const Color(0xFF17181D),
    builder: (sheetContext) => SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(sheetContext).height * .66,
        child: FutureBuilder<List<PlayerTrack>>(
          future: rows,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            final groups = groupVersions(track, snapshot.data ?? const []);
            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
              children: [
                const Text('Версии',
                    style:
                        TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
                if (snapshot.hasError)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text('Не удалось найти другие версии. Нужен интернет.',
                        style: TextStyle(color: Colors.white60)),
                  ),
                for (final version in TrackVersion.values)
                  if (groups[version] != null) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 16, bottom: 4),
                      child: Text(version.label,
                          style: const TextStyle(color: Colors.white54)),
                    ),
                    for (final item in groups[version]!)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(item.title,
                            maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text(item.artist,
                            maxLines: 1, overflow: TextOverflow.ellipsis),
                        trailing: const Icon(Icons.play_arrow_rounded),
                        onTap: () {
                          Navigator.of(sheetContext).pop();
                          PlayerController.instance.playTrack(item);
                        },
                      ),
                  ],
              ],
            );
          },
        ),
      ),
    ),
  );
}
