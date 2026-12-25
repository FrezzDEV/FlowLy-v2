import 'package:flowly/core/data/lyrics/lrclib_service.dart';
import 'package:flowly/core/data/metadata/cover_url.dart';
import 'package:flowly/core/data/metadata/track_metadata.dart';
import 'package:flowly/features/player/artist_tap.dart';
import 'package:flowly/features/player/player_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

PlayerTrack _track({String artist = 'Main', int? id = 5, String? image}) =>
    PlayerTrack(
      title: 'Song',
      artist: artist,
      color: const Color(0xFF343943),
      icon: Icons.music_note_rounded,
      duration: const Duration(seconds: 100),
      deezerId: id,
      deezerArtistId: 1,
      imageUrl: image,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('cover links ask for 1000x1000', () {
    expect(
      highResCover('https://cdn-images.dzcdn.net/images/cover/a/250x250-000000.jpg'),
      'https://cdn-images.dzcdn.net/images/cover/a/1000x1000-000000.jpg',
    );
    expect(
      highResCover('https://lh3.googleusercontent.com/x=w120-h120-l90-rj'),
      'https://lh3.googleusercontent.com/x=w1000-h1000-l90-rj',
    );
    expect(
      highResCover('https://is1-ssl.mzstatic.com/a/100x100bb.jpg'),
      'https://is1-ssl.mzstatic.com/a/1000x1000bb.jpg',
    );
  });

  test('splits credits but keeps "&" names whole', () {
    expect(splitArtistNames('A, B feat. C'), ['A', 'B', 'C']);
    expect(splitArtistNames('Simon & Garfunkel'), ['Simon & Garfunkel']);
  });

  test('takes every contributor from the Deezer track', () async {
    final service = TrackMetadataService(
      fetch: (uri) async => '{"contributors":['
          '{"id":1,"name":"Main"},{"id":2,"name":"Guest"}],'
          '"album":{"cover_xl":"https://e.dzcdn.net/c/1000x1000-0.jpg"}}',
    );
    final track = _track();
    await service.load(track);
    expect(service.artistLine(track), 'Main, Guest');
    expect(service.creditsFor(track).map((c) => c.id), [1, 2]);
  });

  test('a combined line never reuses the main artist ID', () {
    final service = TrackMetadataService(fetch: (_) async => throw 'offline');
    final credits = service.creditsFor(_track(artist: 'A, B'));
    expect(credits.map((c) => c.name), ['A', 'B']);
    expect(credits.map((c) => c.id), [null, null]);
  });

  test('a tapped name resolves to that artist, not a lookalike', () async {
    final service = TrackMetadataService(
      fetch: (uri) async =>
          '{"data":[{"id":9,"name":"Bee Band"},{"id":7,"name":"Bee"}]}',
    );
    final artist = await service.resolveArtist(const ArtistCredit('Bee'));
    expect(artist.id, 7);
  });

  test('uses iTunes when Deezer has no match', () async {
    final service = TrackMetadataService(
      fetch: (uri) async => uri.host == 'itunes.apple.com'
          ? '{"results":[{"trackName":"Song","artistName":"Main",'
              '"trackTimeMillis":100000,'
              '"artworkUrl100":"https://a.mzstatic.com/x/100x100bb.jpg"}]}'
          : '{"data":[]}',
    );
    final track = _track(id: null);
    await service.load(track);
    expect(service.coverFor(track), 'https://a.mzstatic.com/x/1000x1000bb.jpg');
  });

  test('MusicBrainz fills guests and cover when other sources fail', () async {
    final service = TrackMetadataService(
      fetch: (uri) async {
        if (uri.host == 'musicbrainz.org') {
          return '{"recordings":[{"title":"Song","length":100000,'
              '"artist-credit":[{"name":"Main"},{"name":"Guest"}],'
              '"releases":[{"id":"abc"}]}]}';
        }
        if (uri.host == 'coverartarchive.org') {
          return '{"images":[{"front":true,"thumbnails":'
              '{"1200":"http://coverartarchive.org/release/abc/1-1200.jpg"}}]}';
        }
        throw 'offline';
      },
    );
    final track = _track(id: null);
    await service.load(track);
    expect(service.artistLine(track), 'Main, Guest');
    expect(service.coverFor(track),
        'https://coverartarchive.org/release/abc/1-1200.jpg');
  });

  test('finds which name in the line was tapped', () {
    int at(double dx) => artistIndexAt(
          names: const ['AAAA', 'BBBB', 'CCCC'],
          dx: dx,
          style: const TextStyle(fontSize: 10),
          textScaler: TextScaler.noScaling,
        );
    expect(at(1), 0);
    expect(at(75), 1);
    expect(at(10000), 2);
  });

  test('lyrics search drops credits and picks the matching length', () {
    expect(lyricsSearchTitle('Song (feat. Guest)'), 'Song');
    expect(lyricsSearchArtist('A, B'), 'A');
    final match = pickLyricsMatch([
      {'duration': 180, 'syncedLyrics': '[00:01.00]long'},
      {'duration': 101, 'plainLyrics': 'plain'},
      {'duration': 102, 'syncedLyrics': '[00:01.00]right'},
    ], const Duration(seconds: 100));
    expect(match?['syncedLyrics'], '[00:01.00]right');
  });
}
