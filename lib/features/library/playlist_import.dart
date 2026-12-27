/// Reading what the user pasted: a Deezer playlist link, a CSV export
/// (Exportify, TuneMyMusic, Soundiiz) or "Artist - Title" lines.
library;

import '../player/favorite_artists.dart';
import '../player/radio_queue.dart';

typedef ImportEntry = ({String artist, String title});

const int importLimit = 500;

final RegExp _playlistLink = RegExp(
  r'deezer\.com/(?:[a-z]{2}(?:-[a-z]{2})?/)?playlist/(\d+)',
  caseSensitive: false,
);

int? deezerPlaylistId(String input) {
  final match = _playlistLink.firstMatch(input);
  return match == null ? null : int.tryParse(match.group(1)!);
}

/// The short "share" link the Deezer app copies.
Uri? deezerShortLink(String input) {
  final match = RegExp(
    r'https?://(?:link\.deezer\.com|deezer\.page\.link)/\S+',
    caseSensitive: false,
  ).firstMatch(input);
  return match == null ? null : Uri.tryParse(match.group(0)!);
}

String? youtubePlaylistId(String input) => RegExp(
      r'(?:youtube\.com|youtu\.be)/\S*?[?&]list=([A-Za-z0-9_-]{10,80})',
      caseSensitive: false,
    ).firstMatch(input)?.group(1);

/// Artist and title of a playlist item. Music uploads come from an
/// "Artist - Topic" channel; ordinary videos put "Artist - Title" in the name.
ImportEntry youtubeEntry(String title, String uploader) {
  final topic = RegExp(r'\s+-\s+Topic$', caseSensitive: false);
  final channel = uploader
      .replaceFirst(topic, '')
      .replaceFirst(RegExp(r'VEVO$'), '')
      .trim();
  final dash = RegExp(r'\s+[-–—]\s+').firstMatch(title);
  if (!topic.hasMatch(uploader) && dash != null) {
    return (
      artist: title.substring(0, dash.start).trim(),
      title: title.substring(dash.end).trim(),
    );
  }
  return (artist: channel, title: title.trim());
}

List<String> _csvCells(String line, String separator) {
  final cells = <String>[];
  final cell = StringBuffer();
  var quoted = false;
  for (var i = 0; i < line.length; i++) {
    final char = line[i];
    if (char == '"') {
      if (quoted && i + 1 < line.length && line[i + 1] == '"') {
        cell.write('"');
        i++;
      } else {
        quoted = !quoted;
      }
    } else if (char == separator && !quoted) {
      cells.add(cell.toString().trim());
      cell.clear();
    } else {
      cell.write(char);
    }
  }
  cells.add(cell.toString().trim());
  return cells;
}

List<ImportEntry> parseTrackList(String input) {
  final lines = input
      .replaceAll('\uFEFF', '')
      .split(RegExp(r'\r?\n'))
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .toList();
  if (lines.isEmpty) return const [];

  for (final separator in const [',', ';', '\t']) {
    final header = _csvCells(lines.first, separator)
        .map((cell) => cell.toLowerCase())
        .toList();
    final title = header.indexWhere(
      (cell) => const ['track name', 'title', 'track', 'название'].contains(cell),
    );
    final artist = header.indexWhere(
      (cell) => const [
        'artist name(s)',
        'artist name',
        'artist',
        'artists',
        'исполнитель',
      ].contains(cell),
    );
    if (title < 0 || artist < 0) continue;
    return [
      for (final line in lines.skip(1))
        if (_csvCells(line, separator) case final cells
            when cells.length > title &&
                cells.length > artist &&
                cells[title].isNotEmpty)
          (artist: cells[artist], title: cells[title]),
    ].take(importLimit).toList();
  }

  return [
    for (final line in lines)
      if (RegExp(r'\s+[-–—]\s+').firstMatch(line) case final dash?)
        (
          artist: line
              .substring(0, dash.start)
              .replaceFirst(RegExp(r'^\d+[.)]\s*'), ''),
          title: line.substring(dash.end),
        ),
  ].take(importLimit).toList();
}

/// Whether a search result is the requested song and not another version.
bool isSameSong(ImportEntry entry, String title, String artist) {
  if (normalizeTrackText(title) != normalizeTrackText(entry.title)) {
    return false;
  }
  return entry.artist
      .split(RegExp(r'[,;]'))
      .any((name) => creditsArtist(artist, name.trim()));
}
