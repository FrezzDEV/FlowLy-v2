import 'package:flowly/core/settings/playback_settings.dart';
import 'package:flowly/features/player/fade.dart';
import 'package:flowly/features/player/player_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

PlayerTrack _track(int id) => PlayerTrack(
      title: 'Song $id',
      artist: 'Artist',
      color: const Color(0xFF343943),
      icon: Icons.music_note_rounded,
      duration: const Duration(seconds: 100),
      deezerId: id,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('volume fades only at the edges of a track', () {
    const fade = Duration(seconds: 4);
    const length = Duration(seconds: 100);
    expect(fadeVolume(const Duration(seconds: 2), length, fade), .5);
    expect(fadeVolume(const Duration(seconds: 50), length, fade), 1);
    expect(fadeVolume(const Duration(seconds: 99), length, fade), .25);
    expect(fadeVolume(Duration.zero, length, Duration.zero), 1);
  });

  test('quality is remembered', () async {
    SharedPreferences.setMockInitialValues({});
    await PlaybackSettings.instance.load();
    await PlaybackSettings.instance.setQuality(AudioQuality.medium);
    expect(await PlaybackSettings.instance.streamQuality(), AudioQuality.medium);
    final store = await SharedPreferences.getInstance();
    expect(store.getString('flowly.audio.quality.v1'), 'medium');
  });

  test('turning shuffle off restores the order', () {
    final player = PlayerController.instance;
    player.debugQueue = [for (var i = 1; i <= 8; i++) _track(i)];
    final before = player.queue.map((t) => t.deezerId).toList();
    player.toggleShuffle();
    expect(player.queue.map((t) => t.deezerId).toSet(), before.toSet());
    player.toggleShuffle();
    expect(player.queue.map((t) => t.deezerId).toList(), before);
  });

  test('the sleep timer can be set and cancelled', () {
    final player = PlayerController.instance;
    player.setSleepTimer(const Duration(minutes: 15));
    expect(player.hasSleepTimer, isTrue);
    player.sleepAfterCurrent();
    expect(player.sleepAfterTrack, isTrue);
    expect(player.sleepRemaining, isNull);
    player.cancelSleepTimer();
    expect(player.hasSleepTimer, isFalse);
  });
}
