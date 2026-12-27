import 'package:flowly/features/player/player_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

PlayerTrack _upload(String videoId) => PlayerTrack(
      title: 'Same name',
      artist: 'Same artist',
      color: const Color(0xFF343943),
      icon: Icons.music_note_rounded,
      duration: const Duration(seconds: 100),
      videoId: videoId,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('two uploads with one name are told apart in a playlist', () async {
    final player = PlayerController.instance;
    final playlist = await player.createPlaylist('Две загрузки');
    await player.addTrackToPlaylist(playlist.id, _upload('aaaaaaaaaaa'));

    final saved = player.playlistById(playlist.id)!;
    expect(player.playlistContains(saved, _upload('aaaaaaaaaaa')), isTrue);
    expect(player.playlistContains(saved, _upload('bbbbbbbbbbb')), isFalse);
  });
}
