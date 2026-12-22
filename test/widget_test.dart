import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flowly/app.dart';
import 'package:flowly/features/player/player_controller.dart';
import 'package:flowly/features/player/draggable_player.dart';
import 'package:flowly/features/library/playlist_detail_screen.dart';
import 'package:flowly/features/library/catalog_collection_screen.dart';
import 'package:flowly/features/library/library_screen.dart';
import 'package:flowly/examples/circle_reveal_demo_page.dart';
import 'package:flowly/examples/playlist_page.dart';

Future<void> pumpPlayerUi(WidgetTester tester) async {
  // The expanded player deliberately owns a continuously ticking playback clock,
  // so pumpAndSettle would wait forever while a track is playing. Pump explicit
  // frames so controller animations advance deterministically without settling.
  for (var i = 0; i < 24; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

Future<void> pumpUi(WidgetTester tester) async {
  // Artwork shimmer intentionally repeats, so pump finite transition frames
  // instead of waiting for the entire widget tree to become idle.
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  SharedPreferences.setMockInitialValues({});
  setUpAll(() {
    PlayerController.catalog = [
      const PlayerTrack(
        title: 'Midnight Flow',
        artist: 'Unknown Artist',
        album: 'Midnight Flow — Single',
        color: Color(0xFF51416D),
        icon: Icons.music_note_rounded,
        duration: Duration(minutes: 3, seconds: 45),
      ),
      const PlayerTrack(
        title: 'Afterlife',
        artist: 'Ed Sheeran',
        album: 'Afterlife — Single',
        color: Color(0xFF1C6788),
        icon: Icons.water_rounded,
        duration: Duration(minutes: 3, seconds: 45),
      ),
      const PlayerTrack(
        title: 'Someone You Loved',
        artist: 'Lewis Capaldi',
        album: 'Divinely Uninspired to a Hellish Extent',
        color: Color(0xFFB52F17),
        icon: Icons.person_rounded,
        duration: Duration(minutes: 3, seconds: 2),
      ),
      const PlayerTrack(
        title: 'Night Drive',
        artist: 'Kavinsky',
        album: 'OutRun',
        color: Color(0xFF112A45),
        icon: Icons.directions_car_rounded,
        duration: Duration(minutes: 4, seconds: 12),
      ),
      const PlayerTrack(
        title: 'The Night We Met',
        artist: 'Lord Huron',
        album: 'Strange Trails',
        color: Color(0xFF393943),
        icon: Icons.nightlight_round,
        duration: Duration(minutes: 3, seconds: 28),
      ),
      const PlayerTrack(
        title: 'Chill Bill',
        artist: 'Rob Stone',
        album: 'Chill Bill — Single',
        color: Color(0xFF4C171D),
        icon: Icons.person_rounded,
        duration: Duration(minutes: 3, seconds: 17),
      ),
      const PlayerTrack(
        title: 'As It Was',
        artist: 'Harry Styles',
        album: 'Harry’s House',
        color: Color(0xFF332947),
        icon: Icons.door_front_door_rounded,
        duration: Duration(minutes: 2, seconds: 47),
      ),
      const PlayerTrack(
        title: 'Sweater Weather',
        artist: 'The Neighbourhood',
        album: 'I Love You.',
        color: Color(0xFF34423A),
        icon: Icons.forest_rounded,
        duration: Duration(minutes: 4),
      ),
    ];
  });
  test('local recommendations rank listened artists and exclude heard tracks', () {
    const seed = PlayerTrack(
      title: 'Cadillac',
      artist: 'Morgenshtern',
      album: 'Legendary',
      color: Color(0xFF343943),
      icon: Icons.music_note_rounded,
      duration: Duration(minutes: 3),
      deezerId: 101,
    );
    const duplicateWithoutProviderId = PlayerTrack(
      title: 'Cadillac',
      artist: 'Morgenshtern',
      album: 'Legendary',
      color: Color(0xFF343943),
      icon: Icons.music_note_rounded,
      duration: Duration(minutes: 3),
    );
    const sameArtist = PlayerTrack(
      title: 'El Problema',
      artist: 'Morgenshtern',
      album: 'Legendary',
      color: Color(0xFF343943),
      icon: Icons.music_note_rounded,
      duration: Duration(minutes: 2, seconds: 50),
      deezerId: 102,
    );
    const similarArtist = PlayerTrack(
      title: 'Similar Sound',
      artist: 'Similar Artist',
      album: 'Debut',
      color: Color(0xFF343943),
      icon: Icons.music_note_rounded,
      duration: Duration(minutes: 3, seconds: 5),
      deezerId: 103,
      recommendationAffinity: .85,
    );
    const unrelated = PlayerTrack(
      title: 'Classical Piano',
      artist: 'Piano Artist',
      album: 'Nocturnes',
      color: Color(0xFF343943),
      icon: Icons.music_note_rounded,
      duration: Duration(minutes: 5),
      deezerId: 104,
    );

    final results = MusicRecommendationEngine.recommend(
      history: const [seed],
      favorites: const [],
      candidates: const [
        unrelated,
        similarArtist,
        duplicateWithoutProviderId,
        sameArtist,
        seed,
      ],
      limit: 10,
    );

    expect(results, hasLength(2));
    expect(results.first.deezerId, 102);
    expect(results.map((track) => track.deezerId), contains(103));
    expect(results.map((track) => track.deezerId), isNot(contains(101)));
    expect(results.map((track) => track.title), isNot(contains('Cadillac')));
    expect(results.map((track) => track.deezerId), isNot(contains(104)));
  });

  test('playback queue keeps unplayed radio tracks when advancing', () {
    const first = PlayerTrack(
      title: 'Seed Track',
      artist: 'Seed Artist',
      color: Color(0xFF343943),
      icon: Icons.music_note_rounded,
      duration: Duration(minutes: 3),
      deezerId: 301,
    );
    const second = PlayerTrack(
      title: 'Radio Track One',
      artist: 'Radio Artist',
      color: Color(0xFF343943),
      icon: Icons.music_note_rounded,
      duration: Duration(minutes: 3),
      deezerId: 302,
    );
    const third = PlayerTrack(
      title: 'Radio Track Two',
      artist: 'Another Artist',
      color: Color(0xFF343943),
      icon: Icons.music_note_rounded,
      duration: Duration(minutes: 4),
      deezerId: 303,
    );
    const duplicate = PlayerTrack(
      title: 'Radio Track One (duplicate)',
      artist: 'Radio Artist',
      color: Color(0xFF343943),
      icon: Icons.music_note_rounded,
      duration: Duration(minutes: 3),
      deezerId: 302,
    );

    final initial = PlaybackQueueBuilder.build(
      current: first,
      additions: const [second, third],
    );
    expect(initial.map((track) => track.deezerId), [301, 302, 303]);

    final advanced = PlaybackQueueBuilder.build(
      current: second,
      currentQueue: initial,
      additions: const [duplicate],
    );
    expect(advanced.map((track) => track.deezerId), [302, 303]);
  });

  test('a new manual selection does not inherit the previous queue', () {
    const first = PlayerTrack(
      title: 'Old Queue Track',
      artist: 'Old Artist',
      color: Color(0xFF343943),
      icon: Icons.music_note_rounded,
      duration: Duration(minutes: 3),
      deezerId: 401,
    );
    const selected = PlayerTrack(
      title: 'New Selection',
      artist: 'New Artist',
      color: Color(0xFF343943),
      icon: Icons.music_note_rounded,
      duration: Duration(minutes: 3),
      deezerId: 402,
    );
    const staleNext = PlayerTrack(
      title: 'Stale Next',
      artist: 'Stale Artist',
      color: Color(0xFF343943),
      icon: Icons.music_note_rounded,
      duration: Duration(minutes: 3),
      deezerId: 403,
    );

    final result = PlaybackQueueBuilder.build(
      current: selected,
      currentQueue: const [first, staleNext],
    );
    expect(result.map((track) => track.deezerId), [402]);
  });

  test('cold start recommendations use the local catalog', () {
    const first = PlayerTrack(
      title: 'Track One',
      artist: 'Artist One',
      color: Color(0xFF343943),
      icon: Icons.music_note_rounded,
      duration: Duration(minutes: 3),
      deezerId: 201,
    );
    const second = PlayerTrack(
      title: 'Track Two',
      artist: 'Artist Two',
      color: Color(0xFF343943),
      icon: Icons.music_note_rounded,
      duration: Duration(minutes: 4),
      deezerId: 202,
    );

    final results = MusicRecommendationEngine.recommend(
      history: const [],
      favorites: const [],
      candidates: const [first, second],
      limit: 1,
    );

    expect(results, isEmpty);
  });

  test('favorite lookup uses the same identity as playlist mutations', () async {
    final player = PlayerController.instance;
    final track = PlayerController.catalog.first;

    await player.addTrackToPlaylist(
      PlayerController.favoritesPlaylistId,
      track,
    );
    expect(player.isTrackFavorite(track), isTrue);

    await player.removeTrackFromPlaylist(
      PlayerController.favoritesPlaylistId,
      track,
    );
    expect(player.isTrackFavorite(track), isFalse);
  });

  testWidgets('FlowLy opens on home and navigation changes tabs', (tester) async {
    await tester.pumpWidget(const FlowLyApp());

    expect(find.text('Flow'), findsOneWidget);
    expect(find.text('Ly'), findsOneWidget);
    // Popular is intentionally empty on a fresh install: it is ranked
    // from actual FlowLy play events, not the external Deezer chart.
    expect(find.text('Недавние'), findsOneWidget);
    expect(find.text('Популярное'), findsNothing);
    expect(find.byIcon(Icons.skip_next_rounded), findsNothing);

    await tester.tap(find.descendant(
      of: find.byType(NavigationBar),
      matching: find.byIcon(Icons.search_rounded),
    ));
    await pumpUi(tester);
    expect(find.text('Популярные жанры'), findsNothing);
    expect(find.text('Введи название трека или исполнителя'), findsOneWidget);
  });
  testWidgets('settings tab replaces the profile tab', (tester) async {
    await tester.pumpWidget(const FlowLyApp());

    final settingsDestination = find.descendant(
      of: find.byType(NavigationBar),
      matching: find.byIcon(Icons.settings_outlined),
    );
    expect(settingsDestination, findsOneWidget);

    await tester.tap(settingsDestination);
    await pumpUi(tester);

    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text('Настройки'),
      ),
      findsOneWidget,
    );
    expect(find.text('Внешний вид'), findsOneWidget);
    expect(find.text('Язык'), findsOneWidget);
    expect(find.text('Карандаш'), findsNothing);
    expect(find.text('Поделиться профилем'), findsNothing);
    expect(find.text('Редактировать'), findsNothing);
  });

  testWidgets('home favorites quick tile opens the playlist screen', (tester) async {
    await tester.pumpWidget(const FlowLyApp());
    await tester.tap(find.text('Избранное').first);
    await pumpUi(tester);

    expect(find.byType(PlaylistDetailScreen), findsOneWidget);
    expect(find.text('Твои любимые треки'), findsOneWidget);
  });

  testWidgets('track without a Deezer preview does not fake playback', (tester) async {
    final player = PlayerController.instance;
    final track = PlayerController.catalog.first;
    await player.playTrack(track);

    expect(player.currentTrack.title, track.title);
    expect(player.isPlaying, isFalse);
    expect(player.playbackError, contains('preview'));
  });

  testWidgets('profile accent defaults to white', (tester) async {
    await tester.pumpWidget(const FlowLyApp());
    expect(Theme.of(tester.element(find.byType(Scaffold).first)).colorScheme.primary,
        const Color(0xFFF5F5F5));
  });

  testWidgets('playback does not advance without an audio preview', (tester) async {
    final player = PlayerController.instance;
    final track = PlayerController.catalog.first;
    await player.playTrack(track);

    expect(player.isPlaying, isFalse);
    expect(player.progress, 0);
    expect(player.playbackError, contains('preview'));

    await tester.pump(const Duration(seconds: 2));
    expect(player.progress, 0);
    expect(player.isPlaying, isFalse);
  });

  testWidgets('playlists can be created and tracks added and removed', (tester) async {
    final player = PlayerController.instance;
    final playlist = await player.createPlaylist(
      'Тестовый плейлист FlowLy',
      initialTrack: PlayerController.catalog.first,
    );

    expect(playlist.name, 'Тестовый плейлист FlowLy');
    expect(playlist.tracks, hasLength(1));
    expect(playlist.tracks.single.title, PlayerController.catalog.first.title);

    final added = await player.addTrackToPlaylist(
      playlist.id,
      PlayerController.catalog[1],
    );
    expect(added, isTrue);
    expect(player.playlistById(playlist.id)!.tracks, hasLength(2));

    await player.removeTrackFromPlaylist(playlist.id, PlayerController.catalog.first);
    expect(player.playlistById(playlist.id)!.tracks, hasLength(1));
  });

  testWidgets('custom playlists support editing and track reordering', (tester) async {
    final player = PlayerController.instance;
    final playlist = await player.createPlaylist(
      'Плейлист для изменения и порядка',
      initialTrack: PlayerController.catalog[0],
    );
    await player.addTracksToPlaylist(
      playlist.id,
      [PlayerController.catalog[1], PlayerController.catalog[2]],
    );

    await player.reorderPlaylistTracks(playlist.id, 0, 3);
    expect(
      player.playlistById(playlist.id)!.tracks.map((track) => track.title),
      [
        PlayerController.catalog[1].title,
        PlayerController.catalog[2].title,
        PlayerController.catalog[0].title,
      ],
    );

    final updated = await player.updatePlaylistDetails(
      playlist.id,
      name: 'Новое имя плейлиста',
      coverPath: '/test/playlist-cover.png',
    );
    expect(updated, isTrue);
    expect(player.playlistById(playlist.id)!.name, 'Новое имя плейлиста');
    expect(
      player.playlistById(playlist.id)!.coverPath,
      '/test/playlist-cover.png',
    );
  });

  testWidgets('playlist detail screen offers a real bulk download action', (tester) async {
    final player = PlayerController.instance;
    final playlist = await player.createPlaylist(
      'Тест загрузки всех треков',
      initialTrack: PlayerController.catalog.first,
    );
    await player.addTrackToPlaylist(playlist.id, PlayerController.catalog[1]);

    await tester.pumpWidget(
      MaterialApp(home: PlaylistDetailScreen(playlistId: playlist.id)),
    );
    await pumpUi(tester);

    expect(find.text('Тест загрузки всех треков'), findsOneWidget);
    expect(find.text('Скачать все'), findsOneWidget);
    expect(find.text('Midnight Flow'), findsOneWidget);
    expect(find.text('Afterlife'), findsOneWidget);
    final button = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('Скачать все'),
        matching: find.byType(FilledButton),
      ).first,
    );
    expect(button.onPressed, isNotNull);
    expect(find.text('Скачано'), findsNothing);
  });

  testWidgets('downloaded playlist hides redundant downloaded action label', (tester) async {
    final player = PlayerController.instance;
    await player.addTracksToPlaylist(
      PlayerController.downloadsPlaylistId,
      [
        PlayerController.catalog.first.copyWith(localAudioPath: '/offline/track.mp3'),
        PlayerController.catalog[1].copyWith(localAudioPath: '/offline/track-2.mp3'),
      ],
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: PlaylistDetailScreen(
          playlistId: PlayerController.downloadsPlaylistId,
        ),
      ),
    );
    await pumpUi(tester);

    expect(find.text('Скачанные'), findsOneWidget);
    expect(find.text('Скачано'), findsNothing);
    expect(find.text('Скачать все'), findsNothing);
  });

  testWidgets('library categories open artists and albums', (tester) async {
    await tester.pumpWidget(const FlowLyApp());
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.byType(CustomPaint)));
    await pumpUi(tester);

    await tester.tap(find.text('Исполнители'));
    await pumpUi(tester);
    expect(find.text('Ed Sheeran'), findsWidgets);
    await tester.tap(find.text('Ed Sheeran').first);
    await pumpUi(tester);
    expect(find.text('Afterlife'), findsWidgets);
    expect(find.byType(CatalogCollectionScreen), findsOneWidget);

    await tester.tap(find.byIcon(Icons.arrow_back_rounded).last);
    await pumpUi(tester);
    await tester.tap(find.text('Альбомы'));
    await pumpUi(tester);
    await tester.scrollUntilVisible(
      find.text('OutRun'),
      220,
      scrollable: find.descendant(
        of: find.byType(LibraryScreen),
        matching: find.byType(Scrollable),
      ).first,
    );
    await pumpUi(tester);
    expect(find.text('OutRun'), findsOneWidget);
  });

  testWidgets('creating a playlist from the full player menu saves the track', (tester) async {
    final player = PlayerController.instance;
    await tester.pumpWidget(const FlowLyApp());

    if (player.currentTrack.title != PlayerController.catalog.first.title) {
      player.playTrack(PlayerController.catalog.first);
    }
    unawaited(draggablePlayerKey.currentState?.close());
    await pumpPlayerUi(tester);
    unawaited(draggablePlayerKey.currentState?.open());
    await pumpPlayerUi(tester);
    await tester.tap(find.byIcon(Icons.more_horiz_rounded));
    await pumpPlayerUi(tester);

    expect(find.text('Создать новый плейлист'), findsOneWidget);
    await tester.tap(find.text('Создать новый плейлист'));
    await pumpPlayerUi(tester);

    await tester.enterText(find.byType(TextField).last, 'Создан из плеера');
    await tester.tap(find.text('Создать').last);
    await pumpPlayerUi(tester);

    // Creation from the large player should keep the picker open and reveal
    // the new playlist row after scrolling to the bottom of the list.
    expect(find.text('Сохранить в плейлист'), findsOneWidget);
    expect(find.text('Создан из плеера'), findsOneWidget);

    final playlist = player.playlists.firstWhere(
      (item) => item.name == 'Создан из плеера',
    );
    expect(playlist.tracks, contains(player.currentTrack));
    if (player.isPlaying) player.togglePlay();
  });

  testWidgets('playlist screen keeps bottom navigation and mini player visible', (tester) async {
    await tester.pumpWidget(const FlowLyApp());
    await tester.tap(find.text('Избранное').first);
    await pumpUi(tester);

    expect(find.byType(PlaylistDetailScreen), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(DraggableView), findsOneWidget);
    expect(draggablePlayerKey.currentState?.isOpen, isFalse);
    expect(find.byIcon(Icons.skip_next_rounded), findsOneWidget);
  });

  testWidgets('playlist picker stays open and toggles track membership', (tester) async {
    final player = PlayerController.instance;
    await tester.pumpWidget(const FlowLyApp());
    unawaited(draggablePlayerKey.currentState?.close());
    await pumpPlayerUi(tester);
    await player.removeTrackFromPlaylist(
      PlayerController.favoritesPlaylistId,
      player.currentTrack,
    );
    unawaited(draggablePlayerKey.currentState?.open());
    await pumpPlayerUi(tester);
    await tester.tap(find.byIcon(Icons.more_horiz_rounded));
    await pumpPlayerUi(tester);

    expect(find.text('Сохранить в плейлист'), findsOneWidget);
    // Downloads remains available in the library, but not as a save target.
    expect(
      find.descendant(
        of: find.byType(DraggableScrollableSheet).first,
        matching: find.widgetWithText(ListTile, 'Скачанные'),
      ),
      findsNothing,
    );
    await tester.tap(find.text('Избранное').last);
    await pumpPlayerUi(tester);
    expect(find.text('Сохранить в плейлист'), findsOneWidget);
    expect(
      player.playlistById(PlayerController.favoritesPlaylistId)!.tracks,
      contains(player.currentTrack),
    );

    await tester.tap(find.text('Избранное').last);
    await pumpPlayerUi(tester);
    expect(find.text('Сохранить в плейлист'), findsOneWidget);
    expect(
      player.playlistById(PlayerController.favoritesPlaylistId)!.tracks,
      isNot(contains(player.currentTrack)),
    );
    expect(find.byType(SnackBar), findsNothing);
    if (player.isPlaying) player.togglePlay();
  });

  testWidgets('tapping any part of the mini player opens the full player', (tester) async {
    final player = PlayerController.instance;
    await tester.pumpWidget(const FlowLyApp());
    await pumpUi(tester);

    // Tap the album art edge rather than the title or transport buttons.
    await tester.tapAt(const Offset(20, 500));
    await pumpPlayerUi(tester);

    expect(find.byIcon(Icons.keyboard_arrow_down_rounded), findsOneWidget);
    if (player.isPlaying) player.togglePlay();
  });

  testWidgets('circular reveal demo opens the selected playlist and exits', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: CircleRevealDemoPage()));

    expect(find.text('Neon Nights'), findsOneWidget);
    expect(find.text('Dawn Drive'), findsOneWidget);
    expect(find.byType(PlaylistPage), findsNothing);

    await tester.tap(find.text('Dawn Drive'));
    await tester.pumpAndSettle();
    expect(find.byType(PlaylistPage), findsOneWidget);

    expect(find.text('First Light'), findsOneWidget);
    expect(find.byType(IconButton).evaluate().any(
      (element) => (element.widget as IconButton).key != null,
    ), isTrue);

    await tester.tap(find.byIcon(Icons.arrow_back_rounded).last);
    await tester.pumpAndSettle();
    expect(find.byType(PlaylistPage), findsNothing);
    expect(find.text('Подборки'), findsOneWidget);
  });

  testWidgets('mini player opens and closes the full-screen player', (tester) async {
    final player = PlayerController.instance;
    if (player.currentTrack.title != PlayerController.catalog.first.title) {
      player.playTrack(PlayerController.catalog.first);
    }
    await tester.pumpWidget(const FlowLyApp());
    unawaited(draggablePlayerKey.currentState?.close());
    await pumpPlayerUi(tester);

    final miniTitle = find.byKey(
      const ValueKey('mini-title-label'),
    );
    expect(miniTitle, findsOneWidget);
    await tester.tap(miniTitle);
    await pumpPlayerUi(tester);

    expect(find.byIcon(Icons.keyboard_arrow_down_rounded), findsOneWidget);
    await tester.tap(find.byIcon(Icons.keyboard_arrow_down_rounded));
    await pumpPlayerUi(tester);

    expect(find.byIcon(Icons.keyboard_arrow_down_rounded), findsNothing);
    expect(find.byKey(const ValueKey('mini-title-label')), findsOneWidget);
    if (player.isPlaying) player.togglePlay();
  });

}
