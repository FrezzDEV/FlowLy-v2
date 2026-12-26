import 'package:flowly/core/data/metadata/track_metadata.dart';
import 'package:flowly/core/ui/flowly_sheet.dart';
import 'package:flowly/features/home/new_releases.dart';
import 'package:flowly/features/player/player_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final now = DateTime(2026, 12, 25);

  test('new releases are recent, newest first and unique', () {
    final releases = pickReleases([
      {'id': 1, 'title': 'Older', 'release_date': '2026-12-01'},
      {'id': 2, 'title': 'Newest', 'release_date': '2026-12-20'},
      {'id': 2, 'title': 'Newest', 'release_date': '2026-12-20'},
      {'id': 3, 'title': 'Old', 'release_date': '2025-01-01'},
      {'id': 4, 'title': 'Announced', 'release_date': '2027-02-01'},
    ], now: now);
    expect(releases.map((r) => r.id), [2, 1]);
  });

  test('a release is new for thirty days', () {
    expect(isNewRelease(DateTime(2026, 12, 1), now), isTrue);
    expect(isNewRelease(DateTime(2026, 10, 1), now), isFalse);
    expect(isNewRelease(null, now), isFalse);
  });

  test('explicit flag and date come from the Deezer track', () async {
    final service = TrackMetadataService(
      fetch: (_) async =>
          '{"explicit_lyrics":true,"release_date":"2026-12-20",'
          '"album":{"cover_xl":"https://e.dzcdn.net/c/1000x1000-0.jpg"}}',
    );
    const track = PlayerTrack(
      title: 'Song',
      artist: 'Main',
      color: Color(0xFF343943),
      icon: Icons.music_note_rounded,
      duration: Duration(seconds: 100),
      deezerId: 5,
    );
    await service.load(track);
    expect(service.of(track).explicit, isTrue);
    expect(isNewRelease(service.of(track).releaseDate, now), isTrue);
  });

  test('offline recommendations have their own system playlist', () {
    final playlist = PlayerController.instance
        .playlistById(PlayerController.offlinePlaylistId);
    expect(playlist?.isSystem, isTrue);
    expect(playlist?.name, 'Офлайн-рекомендации');
  });

  testWidgets('the sheet runs its action', (tester) async {
    var done = false;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: FlowLySheet(
          title: 'Title',
          actionLabel: 'Go',
          onAction: () => done = true,
          children: const [],
        ),
      ),
    ));
    await tester.tap(find.text('Go'));
    expect(done, isTrue);
  });
}
