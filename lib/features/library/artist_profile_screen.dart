import 'package:flutter/material.dart';

import '../../core/data/deezer/deezer_service.dart';
import '../player/player_controller.dart';
import '../search/artist_profile_screen.dart' as profile;
import 'catalog_collection_screen.dart';

/// The artist profile as a page of its own, opened from the library.
class ArtistProfileScreen extends StatelessWidget {
  const ArtistProfileScreen({
    super.key,
    required this.artistId,
    required this.fallbackTrack,
  });

  final int artistId;
  final PlayerTrack fallbackTrack;

  Future<void> _openAlbum(
    BuildContext context,
    Map<String, dynamic> album,
  ) async {
    final albumId = (album['id'] as num?)?.toInt() ?? 0;
    try {
      final rows = await DeezerService.instance
          .fetchAlbumTracks(albumId, albumFallback: album);
      if (!context.mounted) return;
      Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => CatalogCollectionScreen(
          title: (album['title'] ?? 'Альбом').toString(),
          tracks: rows.map(PlayerController.instance.trackFromDeezer).toList(),
          imageUrl: (album['cover_xl'] ??
                  album['cover_big'] ??
                  album['cover_medium'] ??
                  '')
              .toString(),
          trackCount: (album['nb_tracks'] as num?)?.toInt() ?? 0,
          albumId: albumId,
        ),
      ));
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Не удалось загрузить треки альбома.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: const Color(0xFF08090B),
        body: profile.ArtistProfileScreen(
          artist: {
            'id': artistId,
            'name': fallbackTrack.artist,
            'picture_medium': fallbackTrack.artistImageUrl,
          },
          onOpenArtist: (artist) {
            final id = (artist['id'] as num?)?.toInt();
            if (id == null) return;
            Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => ArtistProfileScreen(
                artistId: id,
                fallbackTrack: PlayerTrack(
                  title: fallbackTrack.title,
                  artist: (artist['name'] ?? '').toString(),
                  color: fallbackTrack.color,
                  icon: fallbackTrack.icon,
                  duration: fallbackTrack.duration,
                  artistImageUrl: artist['picture_medium']?.toString(),
                ),
              ),
            ));
          },
          onOpenAlbum: (album) => _openAlbum(context, album),
          onBack: () => Navigator.of(context).pop(),
        ),
      );
}
