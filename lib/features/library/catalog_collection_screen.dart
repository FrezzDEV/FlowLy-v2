import 'dart:math' show min;

import 'package:flutter/material.dart';


import '../../navigation/reveal_stagger.dart';
import '../player/draggable_player.dart';
import '../player/player_controller.dart';
import 'playlist_sheets.dart';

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
    final artist = tracks.isEmpty ? '' : tracks.first.artist;
    final totalDuration = tracks.fold<int>(0, (sum, track) => sum + track.duration.inSeconds);
    final screenSize = MediaQuery.sizeOf(context);
    final coverHeightLimit = screenSize.height < 700
        ? screenSize.height * .24
        : screenSize.height * .42;
    final coverSize = min(
      min(screenSize.width - 64, 390.0),
      coverHeightLimit,
    );
    String formatDuration(int seconds) =>
        (seconds ~/ 60).toString() + ':' + (seconds % 60).toString().padLeft(2, '0');

    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) => Scaffold(
        backgroundColor: const Color(0xFF050505),
        appBar: AppBar(
          automaticallyImplyLeading: backButtonKey == null,
          leading: IconButton(
            key: backButtonKey,
            tooltip: 'Назад',
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.arrow_back_rounded, size: 29),
          ),
          title: const SizedBox.shrink(),
          backgroundColor: const Color(0xFF050505),
          surfaceTintColor: Colors.transparent,
          actions: [
            if (albumId != null)
              IconButton(
                tooltip: controller.isAlbumSaved(albumId!) ? 'Убрать из библиотеки' : 'Сохранить альбом',
                onPressed: () async {
                  final id = albumId!;
                  final saved = await controller.toggleSavedAlbum(
                    albumId: id,
                    title: title,
                    tracks: controller.isAlbumSaved(id) ? const [] : tracks,
                  );
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(saved ? 'Альбом сохранён в библиотеке' : 'Альбом удалён из библиотеки')),
                    );
                  }
                },
                icon: Icon(controller.isAlbumSaved(albumId!) ? Icons.bookmark_rounded : Icons.bookmark_border_rounded),
              ),
            const IconButton(
              tooltip: 'Трансляция',
              onPressed: null,
              icon: Icon(Icons.cast_rounded),
            ),
            PopupMenuButton<String>(
              tooltip: 'Дополнительно',
              color: const Color(0xFF202020),
              onSelected: (value) {
                if (value == 'save' && albumId != null) {
                  controller.toggleSavedAlbum(albumId: albumId!, title: title, tracks: tracks);
                }
              },
              itemBuilder: (_) => [
                if (albumId != null)
                  const PopupMenuItem(value: 'save', child: Text('Сохранить альбом')),
              ],
              icon: const Icon(Icons.more_vert_rounded),
            ),
            const SizedBox(width: 8),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
          children: [
            Center(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(25),
                child: SizedBox(
                  width: coverSize,
                  height: coverSize,
                  child: imageUrl != null && imageUrl!.isNotEmpty
                      ? Image.network(imageUrl!, fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => _albumArtworkFallback())
                      : _albumArtworkFallback(),
                ),
              ),
            ),
            const SizedBox(height: 25),
            Text(title, textAlign: TextAlign.center, maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 37,
                height: 1.08, fontWeight: FontWeight.w800, letterSpacing: -.8)),
            const SizedBox(height: 12),
            if (artist.isNotEmpty)
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (tracks.first.artistImageUrl != null && tracks.first.artistImageUrl!.isNotEmpty)
                    ClipOval(child: Image.network(tracks.first.artistImageUrl!,
                      width: 38, height: 38, fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const CircleAvatar(radius: 19, child: Icon(Icons.person_rounded))))
                  else
                    const CircleAvatar(radius: 19, backgroundColor: Color(0xFF292929),
                      child: Icon(Icons.person_rounded, size: 20, color: Colors.white70)),
                  const SizedBox(width: 12),
                  Flexible(child: Text(artist, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white70, fontSize: 19, fontWeight: FontWeight.w500))),
                ],
              ),
            const SizedBox(height: 16),
            Text(
              'Альбом  •  ' + (trackCount ?? tracks.length).toString() +
                  ' треков  •  ' + (totalDuration == 0 ? '—' : (totalDuration ~/ 60).toString() + ' мин'),
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white60, fontSize: 16),
            ),
            const SizedBox(height: 27),
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: SizedBox(
                    height: 58,
                    child: ElevatedButton.icon(
                      onPressed: tracks.isEmpty ? null : () {
                        controller.playTrack(tracks.first, queue: tracks);
                        draggablePlayerKey.currentState?.open();
                      },
                      icon: const Icon(Icons.play_arrow_rounded, size: 29),
                      label: const Text('Слушать', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.white, foregroundColor: Colors.black,
                        disabledBackgroundColor: Colors.white24, shape: const StadiumBorder()),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                _AlbumActionButton(icon: Icons.shuffle_rounded, tooltip: 'Перемешать',
                  onPressed: tracks.isEmpty ? null : () {
                    final index = DateTime.now().microsecondsSinceEpoch % tracks.length;
                    controller.playTrack(tracks[index], queue: tracks);
                    draggablePlayerKey.currentState?.open();
                  }),
                const SizedBox(width: 10),
                _AlbumActionButton(icon: Icons.download_rounded, tooltip: 'Скачать альбом',
                  onPressed: tracks.isEmpty ? null : () async {
                    final failures = await controller.downloadTracks(tracks);
                    if (!context.mounted || failures.isEmpty) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Не удалось скачать: ' + failures.length.toString() + ' трек(ов).')));
                  }),
                const SizedBox(width: 10),
                _AlbumActionButton(icon: Icons.more_vert_rounded, tooltip: 'Сохранить альбом',
                  onPressed: albumId == null ? null : () {
                    controller.toggleSavedAlbum(albumId: albumId!, title: title, tracks: tracks);
                  }),
              ],
            ),
            const SizedBox(height: 34),
            ...List<Widget>.generate(tracks.length, (index) {
              final track = tracks[index];
              final isCurrent =
                  (controller.currentTrack.deezerId != null && controller.currentTrack.deezerId == track.deezerId) ||
                  (controller.currentTrack.title == track.title && controller.currentTrack.artist == track.artist);
              final isPlaying = isCurrent && controller.isPlaying;
              return RevealStagger(
                index: index,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  child: Row(
                    children: [
                      SizedBox(width: 29, child: Text((index + 1).toString(),
                        style: const TextStyle(color: Colors.white70, fontSize: 17))),
                      const SizedBox(width: 12),
                      Expanded(
                        child: InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onLongPress: () =>
                              showSaveTrackToPlaylistSheet(context, track),
                          onTap: () {
                            controller.playTrack(track, queue: tracks);
                            draggablePlayerKey.currentState?.open();
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w500)),
                                const SizedBox(height: 4),
                                Text(track.artist, maxLines: 1, overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Colors.white60, fontSize: 15)),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(formatDuration(track.duration.inSeconds),
                        style: const TextStyle(color: Colors.white70, fontSize: 15)),
                      const SizedBox(width: 10),
                      SizedBox(
                        width: 42,
                        height: 42,
                        child: IconButton(
                          tooltip: isPlaying ? 'Пауза' : 'Воспроизвести',
                          padding: EdgeInsets.zero,
                          onPressed: () {
                            if (isCurrent) {
                              controller.togglePlay();
                            } else {
                              controller.playTrack(track, queue: tracks);
                              draggablePlayerKey.currentState?.open();
                            }
                          },
                          icon: Icon(isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                            color: Colors.white, size: 25),
                          style: IconButton.styleFrom(
                            backgroundColor: const Color(0xFF151515),
                            side: const BorderSide(color: Color(0xFF292929), width: 1.2)),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

  Widget _albumArtworkFallback() => Container(
    color: const Color(0xFF202126),
    alignment: Alignment.center,
    child: const Icon(Icons.album_rounded, size: 88, color: Colors.white54),
  );
}

class _AlbumActionButton extends StatelessWidget {
  const _AlbumActionButton({required this.icon, required this.tooltip, required this.onPressed});
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 58,
    height: 58,
    child: IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon, color: Colors.white, size: 23),
      style: IconButton.styleFrom(
        backgroundColor: const Color(0xFF080808),
        side: const BorderSide(color: Color(0xFF424242), width: 1.4)),
    ),
  );
}
