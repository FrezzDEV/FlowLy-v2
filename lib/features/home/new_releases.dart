import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/data/deezer/deezer_service.dart';
import '../../core/data/metadata/cover_url.dart';
import '../../core/data/metadata/track_metadata.dart';
import '../../core/ui/flowly_skeleton.dart';
import '../player/player_controller.dart';

class Release {
  const Release({
    required this.id,
    required this.title,
    required this.artist,
    required this.cover,
    required this.date,
  });

  final int id;
  final String title;
  final String artist;
  final String cover;
  final DateTime date;
}

/// Recent releases, newest first, without repeats. [maxAge] drops old albums
/// of the favorite artists; editorial releases are already recent.
List<Release> pickReleases(
  Iterable<Map<String, dynamic>> rows, {
  required DateTime now,
  Duration maxAge = const Duration(days: 60),
  String artist = '',
}) {
  final seen = <int>{};
  final result = <Release>[];
  for (final row in rows) {
    final id = (row['id'] as num?)?.toInt();
    final title = '${row['title'] ?? ''}'.trim();
    final date = DateTime.tryParse('${row['release_date'] ?? ''}');
    if (id == null || title.isEmpty || date == null) continue;
    if (date.isAfter(now) || now.difference(date) > maxAge) continue;
    if (!seen.add(id)) continue;
    final by = row['artist'];
    result.add(Release(
      id: id,
      title: title,
      artist: by is Map ? '${by['name'] ?? artist}' : artist,
      cover: highResCover('${row['cover_xl'] ?? row['cover_big'] ?? ''}'),
      date: date,
    ));
  }
  result.sort((a, b) => b.date.compareTo(a.date));
  return result;
}

Future<List<Release>> _loadReleases() async {
  final now = DateTime.now();
  Future<List<Release>> ofArtist(String name) async {
    try {
      final artist = await TrackMetadataService.instance
          .resolveArtist(ArtistCredit(name));
      if (artist.id == null) return const [];
      final albums =
          await DeezerService.instance.fetchArtistAlbums(artist.id!, limit: 50);
      return pickReleases(albums, now: now, artist: artist.name)
          .take(3)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  final favorites = await Future.wait(
    PlayerController.instance.favoriteArtists.take(8).map(ofArtist),
  );
  var editorial = const <Release>[];
  try {
    editorial = pickReleases(
      await DeezerService.instance.fetchNewReleases(),
      now: now,
    );
  } catch (_) {
    // The favorites' releases are still shown.
  }
  final mine = favorites.expand((list) => list).toList()
    ..sort((a, b) => b.date.compareTo(a.date));
  final ids = <int>{};
  return [...mine, ...editorial]
      .where((release) => ids.add(release.id))
      .take(20)
      .toList();
}

/// "Новинки" on the home screen. Hidden until something is loaded.
class NewReleasesSection extends StatefulWidget {
  const NewReleasesSection({super.key});

  @override
  State<NewReleasesSection> createState() => _NewReleasesSectionState();
}

class _NewReleasesSectionState extends State<NewReleasesSection> {
  static List<Release> _cache = const [];
  static String _cacheFor = '';
  static DateTime? _loadedAt;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void didUpdateWidget(covariant NewReleasesSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    _refresh();
  }

  Future<void> _refresh() async {
    if (Platform.environment.containsKey('FLUTTER_TEST') || _loading) return;
    final favorites = PlayerController.instance.favoriteArtists.join('|');
    // The home screen rebuilds often; a failed load is retried after a minute.
    final keep = _cache.isEmpty
        ? const Duration(minutes: 1)
        : const Duration(hours: 3);
    final fresh =
        _loadedAt != null && DateTime.now().difference(_loadedAt!) < keep;
    if (fresh && favorites == _cacheFor) return;
    _loading = true;
    final releases = await _loadReleases();
    _loading = false;
    _cacheFor = favorites;
    _loadedAt = DateTime.now();
    if (releases.isEmpty) return;
    _cache = releases;
    if (mounted) setState(() {});
  }

  Future<void> _play(Release release) async {
    try {
      final rows = await DeezerService.instance.fetchAlbumTracks(release.id);
      final tracks = rows
          .map((item) => PlayerTrack(
                title: item.title,
                artist: item.artist,
                album: release.title,
                color: const Color(0xFF343943),
                icon: Icons.music_note_rounded,
                duration: Duration(seconds: item.durationSeconds),
                imageUrl: release.cover.isEmpty ? null : release.cover,
                deezerId: item.id,
                previewUrl: item.previewUrl.isEmpty ? null : item.previewUrl,
                deezerLink: item.link,
                deezerArtistId: item.artistId,
                deezerAlbumId: release.id,
              ))
          .toList();
      if (tracks.isEmpty) return;
      await PlayerController.instance.playTrack(tracks.first, queue: tracks);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Не удалось открыть релиз')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_cache.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 20),
            child: Text(
              'Новинки',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 204,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              scrollDirection: Axis.horizontal,
              itemCount: _cache.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (context, index) {
                final release = _cache[index];
                return SizedBox(
                  width: 154,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => _play(release),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: Image.network(
                            release.cover,
                            width: 154,
                            height: 154,
                            cacheWidth: 462,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) =>
                                const FlowLyArtworkSkeleton(
                                    size: 154, radius: 16),
                          ),
                        ),
                        const SizedBox(height: 7),
                        Text(
                          release.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w600),
                        ),
                        Text(
                          release.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 12, color: Color(0xFFA5A6AC)),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
