import 'package:flowly/features/library/playlist_import.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Deezer links are recognised', () {
    expect(deezerPlaylistId('https://www.deezer.com/ru/playlist/908622995'),
        908622995);
    expect(deezerPlaylistId('deezer.com/playlist/12?utm=x'), 12);
    expect(deezerPlaylistId('https://www.deezer.com/track/12'), isNull);
    expect(deezerShortLink('Слушай: https://link.deezer.com/s/abc'), isNotNull);
  });

  test('YouTube Music playlists are recognised and cleaned', () {
    expect(
      youtubePlaylistId(
          'https://music.youtube.com/playlist?list=PLabcdefghij12&si=x'),
      'PLabcdefghij12',
    );
    expect(youtubePlaylistId('https://youtu.be/abc?t=1'), isNull);

    expect(youtubeEntry('Юморист', 'FACE - Topic'),
        (artist: 'FACE', title: 'Юморист'));
    expect(youtubeEntry('Грибы - Тает лёд', 'Some Channel'),
        (artist: 'Грибы', title: 'Тает лёд'));
  });

  test('an Exportify CSV is read by its headers', () {
    final entries = parseTrackList(
      '"Track URI","Track Name","Artist Name(s)"\n'
      '"x","Song, Part ""2""","Band;Guest"\n',
    );

    expect(entries, hasLength(1));
    expect(entries.single.title, 'Song, Part "2"');
    expect(entries.single.artist, 'Band;Guest');
    expect(isSameSong(entries.single, 'Song, Part "2"', 'Band'), isTrue);
    expect(isSameSong(entries.single, 'Song', 'Band'), isFalse);
  });

  test('plain lines are read as artist and title', () {
    final entries = parseTrackList('1. Face - Юморист\nмусор\nГрибы — Тает лёд');

    expect(entries.map((item) => item.artist), ['Face', 'Грибы']);
    expect(entries.map((item) => item.title), ['Юморист', 'Тает лёд']);
  });
}
