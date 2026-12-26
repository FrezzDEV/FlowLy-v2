import 'dart:io';

import 'package:flowly/core/data/lyrics/lrclib_service.dart';
import 'package:flowly/features/player/player_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

PlayerTrack _track(String title) => PlayerTrack(
      title: title,
      artist: 'Artist',
      color: const Color(0xFF343943),
      icon: Icons.music_note_rounded,
      duration: const Duration(seconds: 100),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('the queue is edited by hand', () async {
    final player = PlayerController.instance;
    final tracks = [for (final name in ['A', 'B', 'C', 'D']) _track(name)];
    await player.playTrack(tracks.first, queue: tracks);
    List<String> titles() =>
        [for (final track in player.queue.take(6)) track.title];
    expect(titles().take(4), ['A', 'B', 'C', 'D']);

    await player.addToQueue(_track('Q1'));
    await player.addToQueue(_track('Q2'));
    expect(titles().take(4), ['A', 'Q1', 'Q2', 'B']);
    await player.playNext(_track('N'));
    expect(titles().take(4), ['A', 'N', 'Q1', 'Q2']);

    // Drag "N" below "Q1"; the current track cannot be moved.
    player.moveInQueue(1, 3);
    expect(titles().take(4), ['A', 'Q1', 'N', 'Q2']);
    player.moveInQueue(0, 3);
    expect(titles().first, 'A');

    player.removeFromQueue(_track('N'));
    expect(titles().take(4), ['A', 'Q1', 'Q2', 'B']);
    expect(player.queue.any((track) => track.title == 'N'), isFalse);
  });

  test('lyrics survive encoding', () {
    final lyrics = decodeLyrics(encodeLyrics(const TrackLyrics(
      plain: 'la',
      synced: [
        LyricsLine(Duration(seconds: 2), 'la la', syllables: [
          LyricsSyllable(
              Duration(seconds: 2), Duration(seconds: 3), 'la'),
        ]),
      ],
    )));
    expect(lyrics.plain, 'la');
    expect(lyrics.synced.single.time, const Duration(seconds: 2));
    expect(lyrics.synced.single.syllables.single.text, 'la');
  });

  test('saved lyrics are read without a network', () async {
    final directory = await Directory.systemTemp.createTemp('lyrics');
    addTearDown(() => directory.delete(recursive: true));
    final service = LrclibService.instance..debugDirectory = directory;
    addTearDown(() => service.debugDirectory = null);
    // The same name the service gives a Deezer track.
    var hash = 0x811c9dc5;
    for (final byte in 'deezer:7'.codeUnits) {
      hash = ((hash ^ byte) * 0x01000193) & 0xffffffff;
    }
    await File('${directory.path}/${hash.toRadixString(16)}_8.json')
        .writeAsString(encodeLyrics(
            const TrackLyrics(plain: 'offline', synced: [])));
    final lyrics = await service.fetch(
      deezerId: 7,
      title: 'Song',
      artist: 'Artist',
      album: 'Album',
      duration: const Duration(seconds: 100),
    );
    expect(lyrics?.plain, 'offline');
  });
}
