import 'package:flowly/core/ui/download_ring.dart';
import 'package:flowly/features/home/new_releases.dart';
import 'package:flowly/features/player/player_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  const channel = MethodChannel('com.frezzdev.flowly/newpipe');

  test('a YouTube Music playlist keeps its own metadata and uploads', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => {
        'title': 'Из YT',
        'tracks': [
          {
            'videoId': 'abcdefghijk',
            'title': 'Song',
            'uploader': 'Singer - Topic',
            'duration': 201,
            'thumbnail': 'https://example.com/a.jpg',
          },
          {'videoId': '', 'title': 'Deleted video', 'uploader': ''},
        ],
      },
    );
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final controller = PlayerController.instance;
    final result = await controller.importPlaylist(
      'https://music.youtube.com/playlist?list=PLabcdefghij123',
    );
    expect(result.added, 1);
    expect(result.missing, isEmpty);
    final playlist =
        controller.playlists.firstWhere((p) => p.name == result.name);
    expect(playlist.isBookmarked, isTrue);
    final track = playlist.tracks.single;
    expect(track.videoId, 'abcdefghijk');
    expect(track.artist, 'Singer');
    expect(track.duration, const Duration(seconds: 201));
  });

  test('a YouTube mix is explained instead of failing silently', () async {
    await expectLater(
      PlayerController.instance.importPlaylist(
        'https://music.youtube.com/watch?v=abcdefghijk&list=RDabcdefghijk',
      ),
      throwsA(isA<FormatException>()),
    );
  });

  test('similar artists take turns and skip the followed', () {
    final similar = pickSimilar([
      [
        {'id': 1, 'name': 'Followed'},
        {'id': 2, 'name': 'A'},
      ],
      [
        {'id': 3, 'name': 'B'},
        {'id': 2, 'name': 'A'},
      ],
    ], ['followed'], limit: 2);
    expect(similar.map((artist) => artist.name), ['B', 'A']);
  });

  testWidgets('the download ring shows 1 to 100 percent', (tester) async {
    for (final (progress, label) in [(0.0, '1%'), (.42, '42%'), (1.0, '100%')]) {
      await tester.pumpWidget(
        MaterialApp(home: DownloadRing(progress: progress)),
      );
      expect(find.text(label), findsOneWidget);
    }
  });
}
