import 'package:flutter/material.dart';

import '../../core/ui/flowly_skeleton.dart';
import '../../core/data/deezer/deezer_service.dart';

import '../../navigation/reveal_stagger.dart';
import '../player/draggable_player.dart';
import '../player/player_controller.dart';

class CatalogCollectionScreen extends StatelessWidget {
  const CatalogCollectionScreen({
    super.key,
    required this.title,
    required this.tracks,
    this.imageUrl,
    this.trackCount,
    this.albumId,
    this.backButtonKey,
  });

  final String title;
  final List<PlayerTrack> tracks;
  final String? imageUrl;
  final int? trackCount;
  final int? albumId;
  final GlobalKey? backButtonKey;

  @override
  Widget build(BuildContext context) {
    final controller = PlayerController.instance;
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) => Scaffold(
        backgroundColor: const Color(0xFF08090B),
        appBar: AppBar(
          automaticallyImplyLeading: backButtonKey == null,
          leading: backButtonKey == null
              ? null
              : RevealHeader(
                  child: IconButton(
                    key: backButtonKey,
                    tooltip: 'Назад',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                ),
          title: RevealHeader(
            child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          backgroundColor: const Color(0xFF08090B),
          surfaceTintColor: Colors.transparent,
          actions: [
            if (albumId != null)
              IconButton(
                tooltip: controller.isAlbumSaved(albumId!) ? 'Убрать из библиотеки' : 'Сохранить альбом',
                onPressed: () async {
                  final id = albumId!;
                  if (controller.isAlbumSaved(id)) {
                    await controller.toggleSavedAlbum(albumId: id, title: title, tracks: const []);
                    return;
                  }
                  try {
                    final first = tracks.isEmpty ? null : tracks.first;
                    final cover = imageUrl ?? first?.imageUrl ?? '';
                    final album = <String, dynamic>{
                      'id': id,
                      'title': title,
                      'cover_xl': cover,
                      'cover_big': cover,
                      'cover_medium': cover,
                      'nb_tracks': trackCount ?? tracks.length,
                      'artist': <String, dynamic>{
                        'id': first?.deezerArtistId,
                        'name': first?.artist ?? '',
                      },
                    };
                    final sourceTracks = await DeezerService.instance.fetchAlbumTracks(
                      id,
                      albumFallback: album,
                    );
                    final savedTracks = sourceTracks.map((item) => PlayerTrack(
                      title: item.title,
                      artist: item.artist,
                      album: item.album,
                      color: first?.color ?? const Color(0xFF343943),
                      icon: Icons.music_note_rounded,
                      duration: Duration(seconds: item.durationSeconds),
                      imageUrl: item.albumCoverUrl.isEmpty ? null : item.albumCoverUrl,
                      deezerId: item.id,
                      previewUrl: item.previewUrl.isEmpty ? null : item.previewUrl,
                      deezerLink: item.link,
                      artistImageUrl: item.artistImageUrl.isEmpty ? null : item.artistImageUrl,
                      deezerArtistId: item.artistId,
                      deezerAlbumId: item.albumId,
                      albumTrackCount: item.albumTrackCount,
                    )).toList();
                    final saved = await controller.toggleSavedAlbum(
                      albumId: id, title: title, tracks: savedTracks,
                    );
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(saved ? 'Альбом сохранён в библиотеке' : 'Не удалось сохранить альбом')),
                      );
                    }
                  } catch (_) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Не удалось сохранить альбом. Проверь подключение.')),
                      );
                    }
                  }
                },
                icon: Icon(controller.isAlbumSaved(albumId!) ? Icons.bookmark_rounded : Icons.bookmark_border_rounded),
              ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 28),
          children: [
            RevealHeader(
              child: Container(
                height: 180,
                margin: const EdgeInsets.fromLTRB(8, 0, 8, 20),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      tracks.isEmpty
                          ? const Color(0xFF272933)
                          : tracks.first.color,
                      const Color(0xFF101116),
                    ],
                  ),
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (imageUrl != null && imageUrl!.isNotEmpty)
                      Image.network(
                        imageUrl!,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                      ),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0x22000000), Color(0x99000000)],
                        ),
                      ),
                    ),
                    Center(
                      child: Icon(
                        tracks.isNotEmpty && tracks.first.artist == title
                            ? Icons.person_rounded
                            : Icons.album_rounded,
                        size: 72,
                        color: Colors.white70,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            RevealHeader(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                child: Text(
                  '${trackCount ?? tracks.length} треков',
                  style: const TextStyle(color: Colors.white60),
                ),
              ),
            ),
            ...List<Widget>.generate(tracks.length, (index) {
              final track = tracks[index];
              final isCurrent =
                  controller.currentTrack.title == track.title &&
                  controller.currentTrack.artist == track.artist;

              return RevealStagger(
                index: index,
                child: ListTile(
                  leading: track.imageUrl == null
                      ? const FlowLyArtworkSkeleton(size: 48, radius: 11)
                      : ClipRRect(
                          borderRadius: BorderRadius.circular(11),
                          child: Image.network(
                            track.imageUrl!,
                            width: 48,
                            height: 48,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) =>
                                const FlowLyArtworkSkeleton(size: 48, radius: 11),
                          ),
                        ),
                  title: Text(track.title),
                  subtitle: Text(track.artist),
                  trailing: IconButton(
                    tooltip: isCurrent && controller.isPlaying
                        ? 'Пауза'
                        : 'Воспроизвести',
                    icon: Icon(
                      isCurrent && controller.isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                    ),
                    onPressed: () {
                      if (isCurrent) {
                        controller.togglePlay();
                      } else {
                        controller.playTrack(track, queue: tracks);
                      }
                    },
                  ),
                  onTap: () {
                    controller.playTrack(track, queue: tracks);
                    draggablePlayerKey.currentState?.open();
                  },
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}
