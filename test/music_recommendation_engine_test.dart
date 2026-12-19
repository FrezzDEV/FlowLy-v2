import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowly/features/player/player_controller.dart';

PlayerTrack track(String title, String artist, {double affinity = 0}) =>
    PlayerTrack(
      title: title,
      artist: artist,
      album: 'Album',
      color: Colors.black,
      icon: Icons.music_note,
      duration: const Duration(minutes: 3),
      recommendationAffinity: affinity,
    );

void main() {
  group('MusicRecommendationEngine', () {
    test('does not present a generic chart as personal recommendations', () {
      final result = MusicRecommendationEngine.recommend(
        history: const <PlayerTrack>[],
        favorites: const <PlayerTrack>[],
        candidates: [track('Chart hit', 'Unrelated artist', affinity: 1)],
      );

      expect(result, isEmpty);
    });

    test('ranks related artists and excludes tracks already heard', () {
      final heard = track('First song', 'Artist A');
      final related = track('Another song', 'Artist A', affinity: .8);
      final unrelated = track('Different song', 'Artist Z', affinity: .2);

      final result = MusicRecommendationEngine.recommend(
        history: [heard],
        favorites: const <PlayerTrack>[],
        candidates: [unrelated, heard, related],
      );

      expect(result, contains(related));
      expect(result, isNot(contains(heard)));
      expect(result, isNot(contains(unrelated)));
    });
  });
}
