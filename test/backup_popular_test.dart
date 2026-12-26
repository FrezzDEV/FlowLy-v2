import 'package:flowly/features/artist/popular_tracks.dart';
import 'package:flowly/features/library/backup.dart';
import 'package:flowly/features/player/player_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

PlayerTrack _track(int id) => PlayerTrack(
      title: 'Song $id',
      artist: 'Artist',
      color: const Color(0xFF343943),
      icon: Icons.music_note_rounded,
      duration: const Duration(seconds: 163),
      deezerId: id,
    );

void main() {
  test('a backup reads back and rejects other files', () {
    final text = const Backup(
      playlists: [
        {'id': 'p1', 'name': 'Mine', 'tracks': <dynamic>[]},
      ],
      artists: ['Face'],
    ).encode(DateTime(2026, 12, 25));
    final backup = Backup.decode(text);
    expect(backup.playlists.single['name'], 'Mine');
    expect(backup.artists, ['Face']);
    expect(() => Backup.decode('{"a":1}'), throwsFormatException);
    expect(() => Backup.decode('not json'), throwsFormatException);
  });

  testWidgets('a profile shows three songs and opens the full list',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: PopularTracks(tracks: [for (var i = 1; i <= 5; i++) _track(i)]),
      ),
    ));
    expect(find.text('Song 3'), findsOneWidget);
    expect(find.text('Song 4'), findsNothing);
    await tester.drag(
      find.byKey(const ValueKey('top-tracks-pages')),
      const Offset(-600, 0),
    );
    await tester.pumpAndSettle();
    expect(find.text('Song 4'), findsOneWidget);
    expect(find.text('Song 3'), findsNothing);
    await tester.tap(find.text('Смотреть все'));
    await tester.pumpAndSettle();
    expect(find.text('Song 4'), findsOneWidget);
    expect(find.textContaining('2:43'), findsWidgets);
  });
}
