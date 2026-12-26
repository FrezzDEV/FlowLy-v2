import 'package:flutter/material.dart';

import '../../core/data/deezer/deezer_service.dart';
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

Future<void> showVersionsSheet(BuildContext context, PlayerTrack track) {
  final rows = DeezerService.instance
      .searchTracks(
          '${primaryArtist(track.artist)} ${baseTitle(track.title)}',
          limit: 50)
      .then((found) => found
          .map(PlayerController.instance.trackFromDeezer)
          .toList(growable: false));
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
