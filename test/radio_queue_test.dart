import 'dart:async';

import 'package:flowly/features/player/player_controller.dart';
import 'package:flowly/features/player/radio_queue.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Test-only fixture. Titles and artists are unique per ID so the local
/// recommender never links unrelated fixtures.
PlayerTrack track(int id, {String? title, String? artist}) => PlayerTrack(
      title: title ?? 't$id',
      artist: artist ?? 'a$id',
      color: const Color(0xFF343943),
      icon: Icons.music_note_rounded,
      duration: const Duration(minutes: 3),
      deezerId: id,
    );

List<PlayerTrack> tracks(int from, int count) =>
    List<PlayerTrack>.generate(count, (i) => track(from + i));

RadioSources only(RadioSource source) => RadioSources(primary: source);

Future<void> settle() =>
    Future<void>.delayed(const Duration(milliseconds: 30));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  group('queue helpers', () {
    test('the same song from two providers is queued once', () {
      final result = uniqueTracks(
        [
          track(1, title: 'Song', artist: 'Band'),
          track(2, title: 'Band - Song (Official Video)', artist: 'Band'),
          track(3, title: 'Other', artist: 'Band'),
          track(3, title: 'Renamed', artist: 'Band'),
          track(4, title: 'Current', artist: 'Band'),
        ],
        exclude: [track(9, title: 'Current', artist: 'Band')],
      );

      expect(result.map((item) => item.deezerId), [1, 3]);
    });

    test('artist names match as a whole', () {
      expect(artistMatches('The Weeknd, Ariana Grande', 'The Weeknd'), isTrue);
      expect(artistMatches('The Neighbourhood', 'The Weeknd'), isFalse);
      expect(artistMatches('AC/DC', 'AC/DC'), isTrue);
    });

    test('a slow primary source does not delay the fallback', () async {
      final primary = Completer<List<PlayerTrack>>();
      final received = <int>[];
      final done = collectRadio(
        sources: RadioSources(
          primary: () => primary.future,
          fallbacks: [() async => [track(11)]],
        ),
        onBatch: (batch) =>
            received.addAll(batch.map((item) => item.deezerId!)),
        isSatisfied: () => false,
        headStart: const Duration(milliseconds: 1),
      );
      await settle();
      expect(received, [11]);

      primary.complete([track(12)]);
      await done;
      expect(received, [11, 12]);
    });
  });

  group('player queue', () {
    late final PlayerController player;
    final broken = <int>{};

    setUpAll(() => player = PlayerController.instance);

    setUp(() {
      broken.clear();
      player.retryDelay = Duration.zero;
      player.debugStartPlayback = (item) async =>
          broken.contains(item.deezerId) ? 'no stream' : null;
      player.debugRadioSources = (_) => const RadioSources();
    });

    List<int> ids() => player.queue.map((item) => item.deezerId!).toList();
    int current() => player.currentTrack.deezerId!;

    test('one selected track gets several unique upcoming tracks', () async {
      player.debugRadioSources = (seed) => only(() async => [
            seed,
            track(1001),
            track(1001),
            track(1002, title: 't1001', artist: 'a1001'),
            track(1003),
            track(1004),
          ]);

      await player.playTrack(track(1000));
      await settle();

      expect(ids(), [1000, 1001, 1003, 1004]);
    });

    test('auto advance, Back and Next keep history and queue', () async {
      player.debugRadioSources =
          (seed) => only(() async => tracks(2001, 5));
      await player.playTrack(track(2000));
      await settle();

      await player.handleTrackCompleted();
      expect(current(), 2001);
      await player.handleTrackCompleted();
      expect(current(), 2002);

      player.previous();
      await settle();
      expect(current(), 2001);
      expect(ids().take(3), [2001, 2002, 2003]);

      player.previous();
      await settle();
      expect(current(), 2000);

      player.next();
      await settle();
      expect(current(), 2001);
    });

    test('playback keeps going after the queue runs out', () async {
      var nextId = 3001;
      player.debugRadioSources = (seed) => only(() async {
            final batch = tracks(nextId, 2);
            nextId += 2;
            return batch;
          });
      await player.playTrack(track(3000));
      await settle();

      final played = <int>[current()];
      for (var i = 0; i < 12; i++) {
        await player.handleTrackCompleted();
        await settle();
        played.add(current());
      }

      expect(played, List<int>.generate(13, (i) => 3000 + i));
    });

    test('a failing source falls back to the next one', () async {
      player.debugRadioSources = (_) => RadioSources(
            primary: () async => throw StateError('503'),
            fallbacks: [() async => tracks(4001, 3)],
          );

      await player.playTrack(track(4000));
      await settle();

      expect(ids(), [4000, 4001, 4002, 4003]);
    });

    test('a temporary outage at the end of the queue is retried', () async {
      var calls = 0;
      player.debugRadioSources = (_) => only(() async {
            if (++calls < 3) throw StateError('timeout');
            return tracks(5001, 3);
          });
      await player.playTrack(track(5000));
      await settle();

      await player.handleTrackCompleted();

      expect(current(), 5001);
    });

    test('a long outage is reported and Next tries again', () async {
      var available = false;
      player.debugRadioSources = (_) => only(() async {
            if (!available) throw StateError('down');
            return tracks(6001, 3);
          });
      await player.playTrack(track(6000));
      await settle();

      await player.handleTrackCompleted();
      expect(current(), 6000);
      expect(player.playbackError, isNotNull);

      available = true;
      player.next();
      await settle();
      expect(current(), 6001);
    });

    test('album tracks play in order, then recommendations', () async {
      final album = tracks(7000, 4);
      player.debugRadioSources =
          (seed) => only(() async => [album[2], ...tracks(7101, 3)]);

      await player.playTrack(album[1], queue: album);
      await settle();
      expect(ids(), [7001, 7002, 7003, 7101, 7102, 7103]);

      await player.handleTrackCompleted();
      expect(current(), 7002);
    });

    test('repeat all restarts the album', () async {
      final album = tracks(8000, 3);
      while (player.repeatMode != PlaybackRepeatMode.all) {
        player.cycleRepeatMode();
      }
      addTearDown(() {
        while (player.repeatMode != PlaybackRepeatMode.off) {
          player.cycleRepeatMode();
        }
      });
      await player.playTrack(album[1], queue: album);

      await player.handleTrackCompleted();
      expect(current(), 8002);
      await player.handleTrackCompleted();
      expect(current(), 8000);
      expect(ids(), [8000, 8001, 8002]);
    });

    test('an unavailable track is skipped on auto advance', () async {
      broken.add(9001);
      player.debugRadioSources = (_) => only(() async => tracks(9001, 4));
      await player.playTrack(track(9000));
      await settle();

      await player.handleTrackCompleted();
      expect(current(), 9002);

      // Back goes to the last track that actually played.
      player.previous();
      await settle();
      expect(current(), 9000);
    });

    test('several unavailable tracks are skipped on Next', () async {
      broken.addAll([9101, 9102, 9103, 9104]);
      player.debugRadioSources = (_) => only(() async => tracks(9101, 7));

      await player.playTrack(track(9100));
      await settle();
      await player.handleTrackCompleted();
      await settle();

      expect(current(), 9105);
    });

    test('a track chosen by hand is not skipped', () async {
      broken.add(9150);
      player.debugRadioSources = (_) => only(() async => tracks(9151, 6));

      await player.playTrack(track(9150));
      await settle();

      expect(current(), 9150);
    });

    test('only the same recording replaces a Deezer track', () {
      bool same(String title, String artist, int seconds) => isSameRecording(
            title: title,
            artist: artist,
            duration: Duration(seconds: seconds),
            wantedTitle: 'Тает лёд (feat. X)',
            wantedArtist: 'Грибы',
            wantedDuration: const Duration(seconds: 200),
          );

      expect(same('Грибы - Тает лёд', 'Грибы', 203), isTrue);
      expect(same('Тает лёд', 'Griby', 201), isTrue);
      expect(same('Тает лёд', 'Griby', 215), isFalse);
      expect(same('Тает лёд (Remix)', 'Грибы', 200), isFalse);
    });

    test('an offline error keeps the queue', () async {
      player.debugRadioSources = (_) => only(() async => tracks(9201, 4));
      await player.playTrack(track(9200));
      await settle();
      player.debugStartPlayback =
          (_) async => 'SocketException: Failed host lookup';

      await player.handleTrackCompleted();

      expect(current(), 9201);
      expect(ids(), [9201, 9202, 9203, 9204]);
    });

    test('the queue is full before the radio answers', () async {
      final radio = Completer<List<PlayerTrack>>();
      player.debugRadioSources = (_) => only(() => radio.future);
      player.debugInstantTracks = tracks(9301, 4);

      await player.playTrack(track(9300));

      expect(ids(), [9300, 9301, 9302, 9303, 9304]);

      radio.complete(tracks(9311, 5));
      await settle();
      player.debugInstantTracks = null;

      expect(ids(), [9300, 9311, 9312, 9313, 9314, 9315]);
    });

    test('late results from an old queue are ignored', () async {
      final old = Completer<List<PlayerTrack>>();
      player.debugRadioSources = (seed) => seed.deezerId == 10000
          ? only(() => old.future)
          : only(() async => tracks(10101, 3));

      await player.playTrack(track(10000));
      await player.playTrack(track(10100));
      old.complete(tracks(10001, 3));
      await settle();

      expect(ids(), [10100, 10101, 10102, 10103]);
    });

    test('pause cancels a pending automatic transition', () async {
      final slow = Completer<List<PlayerTrack>>();
      player.debugRadioSources = (_) => only(() => slow.future);
      await player.playTrack(track(11000));

      final transition = player.handleTrackCompleted();
      await settle();
      await player.togglePlay();
      slow.complete(tracks(11001, 3));
      await transition;

      expect(current(), 11000);
      expect(ids(), [11000, 11001, 11002, 11003]);
    });
  });
}
