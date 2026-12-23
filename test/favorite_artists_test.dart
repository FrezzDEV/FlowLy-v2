import 'package:flowly/features/player/favorite_artists.dart';
import 'package:flowly/features/player/player_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

PlayerTrack track(int id, String artist, {String? title}) => PlayerTrack(
      title: title ?? 't$id',
      artist: artist,
      color: const Color(0xFF343943),
      icon: Icons.music_note_rounded,
      duration: const Duration(minutes: 3),
      deezerId: id,
    );

ArtistCatalog catalog(String name, List<PlayerTrack> tracks) => ArtistCatalog(
      name: name,
      tracks: tracks,
      related: const [],
      fetchedAt: DateTime.now(),
    );

void main() {
  test('artists are matched by whole name', () {
    expect(creditsArtist('Queen, David Bowie', 'Queen'), isTrue);
    expect(creditsArtist('Queens of the Stone Age', 'Queen'), isFalse);
    expect(creditsArtist('Black Star', 'Black'), isFalse);
    expect(creditsArtist('Earth, Wind & Fire', 'Earth, Wind & Fire'), isTrue);
  });

  test('the pool follows the selection and survives failures', () async {
    final pool = FavoriteArtistPool(maxAge: Duration.zero)
      ..select(['A', 'B']);
    await pool.refresh((name) async =>
        catalog(name, [track(name == 'A' ? 1 : 2, name)]));
    expect(pool.tracks.map((item) => item.artist), ['A', 'B']);

    await pool.refresh((_) async => throw StateError('offline'));
    expect(pool.tracks, hasLength(2));

    pool.select(['B']);
    expect(pool.tracks.map((item) => item.artist), ['B']);
  });

  test('an artist removed while loading does not come back', () async {
    final pool = FavoriteArtistPool()..select(['A']);
    await pool.refresh((name) async {
      pool.select([]);
      return catalog(name, [track(1, name)]);
    });
    expect(pool.tracks, isEmpty);
  });

  test('For you holds up to 60% favorites and three songs per artist', () {
    final result = blendFavorites(
      favorites: [
        for (var i = 0; i < 40; i++) track(i, 'Fav ${i % 8}'),
      ],
      others: [for (var i = 100; i < 140; i++) track(i, 'Other $i')],
    );
    expect(result, hasLength(24));
    expect(
      result.where((item) => item.artist.startsWith('Fav')).length,
      14,
    );

    final single = blendFavorites(
      favorites: [for (var i = 0; i < 10; i++) track(i, 'Fav')],
      others: [for (var i = 100; i < 140; i++) track(i, 'Other $i')],
    );
    expect(single.where((item) => item.artist == 'Fav'), hasLength(3));
  });

  test('every fourth autoplay track is by a favorite', () {
    final result = weaveFavorites(
      upcoming: [track(0, 'Seed')],
      fresh: [for (var i = 1; i <= 7; i++) track(i, 'Other $i')],
      favorites: [track(50, 'Fav'), track(51, 'Fav'), track(52, 'Fav')],
      names: ['Fav'],
      seedArtist: 'Seed',
    );
    expect(
      result.map((item) => item.deezerId),
      [1, 2, 50, 3, 4, 5, 51, 6, 7],
    );
  });

  test('excluded categories are read from version markers only', () {
    const excluded = {'live', 'remix'};
    bool hidden(String title) =>
        isExcludedVersion(track(1, 'A', title: title), excluded);

    expect(hidden('Song (Live at Wembley)'), isTrue);
    expect(hidden('Song - DJ Remix'), isTrue);
    expect(hidden('Live and Let Die'), isFalse);
    expect(hidden('Alive (Official Video)'), isFalse);
  });
}
