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

/// Artists similar to the followed ones, without the followed themselves.
List<({int id, String name})> pickSimilar(
  List<List<Map<String, dynamic>>> related,
  Iterable<String> followed, {
  int limit = 10,
}) {
  final skip = {for (final name in followed) name.trim().toLowerCase()};
  final result = <({int id, String name})>[];
  final seen = <int>{};
  // One from each followed artist in turn, so that all of them count.
  for (var row = 0; result.length < limit; row++) {
    var any = false;
    for (final list in related) {
      if (row >= list.length) continue;
      any = true;
      final id = (list[row]['id'] as num?)?.toInt();
      final name = '${list[row]['name'] ?? ''}'.trim();
      if (id == null || name.isEmpty || !seen.add(id)) continue;
      if (skip.contains(name.toLowerCase())) continue;
      result.add((id: id, name: name));
      if (result.length == limit) break;
    }
    if (!any) break;
  }
  return result;
}

/// The followed artists' releases first, then those of similar artists.
/// Editorial releases only stand in while nobody is followed.
Future<List<Release>> _loadReleases() async {
  final now = DateTime.now();
  Future<List<Release>> albumsOf(int id, String name) async {
    try {
      final albums =
          await DeezerService.instance.fetchArtistAlbums(id, limit: 50);
      return pickReleases(albums, now: now, artist: name).take(3).toList();
    } catch (_) {
      return const [];
    }
  }

  final followed =
      PlayerController.instance.favoriteArtists.take(8).toList();
  if (followed.isEmpty) {
    try {
      return pickReleases(
        await DeezerService.instance.fetchNewReleases(),
        now: now,
      ).take(20).toList();
    } catch (_) {
      return const [];
    }
  }

  final artists = await Future.wait(followed.map((name) async {
    try {
      final artist = await TrackMetadataService.instance
          .resolveArtist(ArtistCredit(name));
      return artist.id == null ? null : (id: artist.id!, name: artist.name);
    } catch (_) {
      return null;
    }
  }));
  final found = artists.whereType<({int id, String name})>().toList();

  Future<List<Release>> newestOf(
    List<({int id, String name})> list,
  ) async {
    final releases = await Future.wait(
      list.map((artist) => albumsOf(artist.id, artist.name)),
    );
    return releases.expand((r) => r).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
  }

  final mine = await newestOf(found);
  final related = await Future.wait(found.map((artist) async {
    try {
      return await DeezerService.instance
          .fetchRelatedArtists(artist.id, limit: 5);
    } catch (_) {
      return const <Map<String, dynamic>>[];
    }
  }));
  final similar = await newestOf(pickSimilar(related, followed));

  final ids = <int>{};
  return [...mine, ...similar]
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
    final changed = favorites != _cacheFor;
    _cacheFor = favorites;
    _loadedAt = DateTime.now();
    // A failed reload keeps what is shown, unless it is for other artists.
    if (releases.isEmpty && !changed) return;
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
