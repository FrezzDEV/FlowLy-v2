import 'package:flowly/features/player/player_controller.dart';
import 'package:flowly/features/player/track_versions.dart';
import 'package:flowly/features/profile/listening_stats.dart';
import 'package:flowly/features/profile/profile_screen.dart';
import 'package:flowly/features/profile/year_recap.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

PlayerTrack _track(String title, {int seconds = 200}) => PlayerTrack(
      title: title,
      artist: 'Singer',
      color: const Color(0xFF343943),
      icon: Icons.music_note_rounded,
      duration: Duration(seconds: seconds),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('versions of one song are grouped', () {
    expect(versionOf('Song (Live at Wembley)'), TrackVersion.live);
    expect(versionOf('Song - Remastered 2011'), TrackVersion.remastered);
    expect(versionOf('Live and Let Die'), TrackVersion.original);
    final groups = groupVersions(_track('Song'), [
      _track('Song (Acoustic)'),
      _track('Song (DJ Remix)', seconds: 240),
      _track('Another Song'),
    ]);
    expect(groups.keys.toSet(), {
      TrackVersion.original,
      TrackVersion.acoustic,
      TrackVersion.remix,
    });
  });

  test('YouTube Music rows keep the song name', () {
    final remix = versionFromYoutube(
      (videoId: 'abcdefghijk', title: 'Song - Remix', uploader: 'Band - Topic', duration: 200, thumbnail: ''),
      'Band',
    )!;
    expect(remix.title, 'Song - Remix');
    expect(remix.artist, 'Band');
    final upload = versionFromYoutube(
      (videoId: 'abcdefghijk', title: 'Band - Song (Live)', uploader: 'Fan', duration: 200, thumbnail: ''),
      'Band',
    )!;
    expect(upload.title, 'Song (Live)');
  });

  test('the recap takes the latest year that was listened in', () {
    final summary = yearSummary({
      '2025-11': MonthStats(seconds: 60),
      '2025-12': MonthStats(seconds: 600),
    }, 2026);
    expect(summary.year, 2025);
    expect(summary.stats.seconds, 660);
    expect(summary.bestMonth, '2025-12');
  });

  test('listening is summed by month, artist and genre', () {
    final first = MonthStats()
      ..add(
        listened: 60,
        artist: 'A',
        track: 'A - x',
        trackGenres: ['Pop'],
        hour: 20,
      );
    final total = MonthStats()
      ..merge(first)
      ..merge(MonthStats.fromJson(first.toJson()));
    expect(total.seconds, 120);
    expect(topOf(total.artists).single.value, 120);
    expect(topOf(total.dayParts).single.key, 'Вечером');
    expect(listenedText(3660), '1 ч 1 мин');
    expect(monthTitle('2026-12'), 'Декабрь 2026');
  });
}
