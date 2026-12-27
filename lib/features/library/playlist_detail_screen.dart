import '../../core/ui/download_ring.dart';
import '../../core/ui/library_gradients.dart';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/theme/flowly_accent.dart';
import '../../core/ui/flowly_skeleton.dart';

import '../../navigation/reveal_stagger.dart';
import '../player/player_controller.dart';
import '../../core/ui/flowly_sheet.dart';
import '../player/draggable_player.dart';
import 'playlist_sheets.dart';

class PlaylistDetailScreen extends StatelessWidget {
  const PlaylistDetailScreen({
    super.key,
    required this.playlistId,
    this.backButtonKey,
  });

  final String playlistId;
  final GlobalKey? backButtonKey;

  Future<void> _sharePlaylist(
    BuildContext context,
    MusicPlaylist playlist,
  ) async {
    final tracks = playlist.tracks
        .map((track) => '${track.title} — ${track.artist}')
        .join('\n');
    final text = tracks.isEmpty
        ? 'Плейлист «${playlist.name}» в FlowLy'
        : 'Плейлист «${playlist.name}» в FlowLy\n\n$tracks';
    await SharePlus.instance.share(
      ShareParams(title: playlist.name, text: text),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = PlayerController.instance;
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final playlist = controller.playlistById(playlistId);
        if (playlist == null) {
          return Scaffold(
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
              title: const RevealHeader(child: Text('Плейлист')),
            ),
            body: const Center(child: Text('Плейлист не найден')),
          );
        }

        final isFavorites =
            playlist.id == PlayerController.favoritesPlaylistId;
        final isDownloads =
            playlist.id == PlayerController.downloadsPlaylistId ||
                playlist.id == PlayerController.offlinePlaylistId;
        final isOffline = playlist.id == PlayerController.offlinePlaylistId;
        final ownPlaylist =
            !playlist.isSystem && !playlist.id.startsWith('saved_album_');
        final downloadsPlaylist = controller.playlistById(
          PlayerController.downloadsPlaylistId,
        )!;
        final allTracksDownloaded = playlist.tracks.isNotEmpty &&
            playlist.tracks.every(
              (track) => downloadsPlaylist.tracks.any(
                (downloaded) =>
                    downloaded.title == track.title &&
                    downloaded.artist == track.artist &&
                    downloaded.localAudioPath != null &&
                    File(downloaded.localAudioPath!).existsSync(),
              ),
            );
        final bannerColor = isFavorites
            ? const Color(0xFF8E54E9)
            : isOffline
                ? const Color(0xFFFF5F6D)
                : isDownloads
                ? const Color(0xFF1E88E5)
                : playlist.tracks.isNotEmpty
                    ? playlist.tracks.first.color
                    : const Color(0xFF275F7D);

        return Scaffold(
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
            title: const RevealHeader(child: Text('Плейлист')),
            centerTitle: true,
            backgroundColor: const Color(0xFF08090B),
            surfaceTintColor: Colors.transparent,
            actions: [
              if (ownPlaylist)
                IconButton(
                  tooltip: 'Удалить плейлист',
                  icon: const Icon(Icons.delete_outline_rounded),
                  onPressed: () => _deletePlaylist(context, playlist),
                ),
            ],
          ),
          body: SafeArea(
            top: false,
            child: CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: double.infinity,
                          height: 214,
                          clipBehavior: Clip.antiAlias,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(22),
                            gradient: isFavorites
                                ? favoritesGradient
                                : isOffline
                                    ? offlineGradient
                                    : isDownloads
                                    ? downloadsGradient
                                    : LinearGradient(
                                        begin: Alignment.topLeft,
                                        end: Alignment.bottomRight,
                                        colors: [
                                          bannerColor,
                                          Color.lerp(
                                            bannerColor,
                                            const Color(0xFF101116),
                                            .78,
                                          )!,
                                        ],
                                      ),
                          ),
                          child: Stack(
                            children: [
                              if (playlist.coverPath != null)
                                Positioned.fill(
                                  child: Image.file(
                                    File(playlist.coverPath!),
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, __, ___) =>
                                        const SizedBox.shrink(),
                                  ),
                                )
                              else if (!playlist.isSystem &&
                                  playlist.tracks.isNotEmpty &&
                                  playlist.tracks.first.imageUrl != null)
                                Positioned.fill(
                                  child: Image.network(
                                    playlist.tracks.first.imageUrl!,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, __, ___) =>
                                        const SizedBox.shrink(),
                                  ),
                                ),
                              const Positioned.fill(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [
                                        Color(0x22000000),
                                        Color(0xCC000000),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              Positioned(
                                left: 20,
                                right: 20,
                                bottom: 20,
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    if (playlist.coverPath != null)
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(16),
                                        child: Image.file(
                                          File(playlist.coverPath!),
                                          width: 72,
                                          height: 72,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, __, ___) =>
                                              _playlistArtworkFallback(
                                            isFavorites: isFavorites,
                                            isDownloads: isDownloads,
                                            isOffline: isOffline,
                                            color: bannerColor,
                                          ),
                                        ),
                                      )
                                    else if (playlist.tracks.isNotEmpty &&
                                        playlist.tracks.first.imageUrl != null)
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(16),
                                        child: Image.network(
                                          playlist.tracks.first.imageUrl!,
                                          width: 72,
                                          height: 72,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, __, ___) =>
                                              _playlistArtworkFallback(
                                            isFavorites: isFavorites,
                                            isDownloads: isDownloads,
                                            isOffline: isOffline,
                                            color: bannerColor,
                                          ),
                                        ),
                                      )
                                    else
                                      _playlistArtworkFallback(
                                        isFavorites: isFavorites,
                                        isDownloads: isDownloads,
                                        isOffline: isOffline,
                                        color: bannerColor,
                                      ),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            isFavorites
                                                ? 'Твои любимые треки'
                                                : isDownloads
                                                    ? 'Сохранённая музыка'
                                                    : 'Твоя подборка',
                                            style: const TextStyle(
                                              color: Colors.white70,
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          const SizedBox(height: 5),
                                          Text(
                                            playlist.name,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 25,
                                              height: 1.05,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                          const SizedBox(height: 5),
                                          Text(
                                            '${playlist.tracks.length} треков',
                                            style: const TextStyle(
                                              color: Colors.white70,
                                              fontSize: 13,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 18),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                playlist.tracks.isEmpty
                                    ? 'Пока нет треков'
                                    : 'Треки',
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (!playlist.isSystem) ...[
                              IconButton(
                                tooltip: 'Поделиться плейлистом',
                                onPressed: () => _sharePlaylist(context, playlist),
                                icon: const Icon(Icons.share_rounded, size: 22),
                              ),
                              IconButton(
                                tooltip: playlist.isBookmarked
                                    ? 'Убрать из закладок'
                                    : 'Сохранить в закладки',
                                onPressed: () =>
                                    controller.togglePlaylistBookmark(playlistId),
                                icon: Icon(
                                  playlist.isBookmarked
                                      ? Icons.bookmark_rounded
                                      : Icons.bookmark_border_rounded,
                                  size: 22,
                                ),
                              ),
                              IconButton(
                                tooltip: 'Изменить плейлист',
                                onPressed: () async {
                                  await showEditPlaylistDialog(context, playlistId);
                                },
                                icon: const Icon(Icons.edit_rounded, size: 22),
                              ),
                            ],
                            if (!isDownloads)
                              ValueListenableBuilder<int>(
                                valueListenable: controller.downloadRevision,
                                builder: (context, _, __) {
                                  final progress =
                                      controller.batchProgressOf(playlistId);
                                  if (progress != null) {
                                    return SizedBox(
                                      width: 48,
                                      height: 48,
                                      child: Center(
                                        child: DownloadRing(
                                          progress: progress,
                                          color: FlowLyAccent.color,
                                        ),
                                      ),
                                    );
                                  }
                                  return IconButton(
                                tooltip: allTracksDownloaded
                                    ? 'Все треки уже загружены'
                                    : 'Скачать плейлист',
                                onPressed: playlist.tracks.isEmpty || allTracksDownloaded
                                    ? null
                                    : () async {
                                        final failures = await controller.downloadTracks(
                                          playlist.tracks,
                                          batchId: playlistId,
                                        );
                                        if (!context.mounted || failures.isEmpty) return;
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          SnackBar(content: Text('Не удалось скачать: ${failures.length} трек(ов).')),
                                        );
                                      },
                                icon: const Icon(Icons.download_rounded, size: 23),
                                color: FlowLyAccent.color,
                                disabledColor: Colors.white30,
                              );
                                },
                              ),
                          ],
                        ),
                        if (!isDownloads && playlist.tracks.isNotEmpty)
                          const Padding(
                            padding: EdgeInsets.only(top: 8),
                            child: Text(
                              'Треки будут загружены для прослушивания офлайн.',
                              style: TextStyle(
                                color: Colors.white54,
                                fontSize: 12,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                if (playlist.tracks.isEmpty)
                  const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(32, 12, 32, 44),
                      child: Column(
                        children: [
                          Icon(
                            Icons.queue_music_rounded,
                            size: 54,
                            color: Colors.white30,
                          ),
                          SizedBox(height: 12),
                          Text(
                            'Здесь пока пусто',
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 16,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 28),
                    sliver: SliverReorderableList(
                      itemCount: playlist.tracks.length,
                      onReorder: (oldIndex, newIndex) {
                        controller.reorderPlaylistTracks(
                          playlistId,
                          oldIndex,
                          newIndex,
                        );
                      },
                      itemBuilder: (context, index) {
                        final track = playlist.tracks[index];
                        final isCurrent =
                            track.title == controller.currentTrack.title &&
                            track.artist == controller.currentTrack.artist;
                        final itemId =
                            '$playlistId:${track.deezerId ?? track.videoId ?? track.title}:'
                            '${track.artist}';
                        return Dismissible(
                          key: ValueKey('dismiss:$itemId'),
                          direction: DismissDirection.endToStart,
                          background: Container(
                            alignment: Alignment.centerRight,
                            padding: const EdgeInsets.only(right: 22),
                            color: Colors.red.withValues(alpha: .18),
                            child: const Icon(
                              Icons.delete_outline_rounded,
                              color: Colors.redAccent,
                            ),
                          ),
                          onDismissed: (_) => controller.removeTrackFromPlaylist(
                            playlistId,
                            track,
                          ),
                          child: ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            leading: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SizedBox(
                                  width: 16,
                                  child: Text(
                                    '${index + 1}',
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: Colors.white54,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(3),
                                  child: track.localArtworkPath != null
                                      ? Image.file(
                                          File(track.localArtworkPath!),
                                          width: 36,
                                          height: 36,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, __, ___) =>
                                              _playlistTrackNetworkArtwork(track),
                                        )
                                      : _playlistTrackNetworkArtwork(track),
                                ),
                              ],
                            ),
                            title: Text(
                              track.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: isCurrent
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: isCurrent
                                    ? FlowLyAccent.color
                                    : Colors.white,
                              ),
                            ),
                            subtitle: Text(
                              track.artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Colors.white60),
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                ReorderableDelayedDragStartListener(
                                  index: index,
                                  child: const SizedBox(
                                    width: 36,
                                    height: 44,
                                    child: Icon(
                                      Icons.drag_handle_rounded,
                                      color: Colors.white54,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: isCurrent && controller.isPlaying
                                      ? 'Пауза'
                                      : 'Воспроизвести',
                                  icon: Icon(
                                    isCurrent && controller.isPlaying
                                        ? Icons.pause_rounded
                                        : Icons.play_arrow_rounded,
                                    color: isCurrent
                                        ? FlowLyAccent.color
                                        : Colors.white70,
                                  ),
                                  onPressed: () {
                                    if (isCurrent) {
                                      controller.togglePlay();
                                    } else {
                                      controller.playTrack(track, queue: playlist.tracks);
                                    }
                                  },
                                ),
                              ],
                            ),
                            onLongPress: () =>
                                showSaveTrackToPlaylistSheet(context, track),
                            onTap: () {
                              controller.playTrack(track, queue: playlist.tracks);
                              draggablePlayerKey.currentState?.open();
                            },
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

Widget _playlistTrackNetworkArtwork(PlayerTrack track) {
  if (track.imageUrl == null || track.imageUrl!.isEmpty) {
    return const FlowLyArtworkSkeleton(size: 36, radius: 8);
  }
  return Image.network(track.imageUrl!, width: 36, height: 36, fit: BoxFit.cover,
    errorBuilder: (_, __, ___) => const FlowLyArtworkSkeleton(size: 36, radius: 8));
}

Future<void> _deletePlaylist(
  BuildContext context,
  MusicPlaylist playlist,
) async {
  final confirmed = await showFlowLySheet<bool>(
    context,
    (sheetContext) => FlowLySheet(
      title: 'Удалить плейлист?',
      subtitle: '«${playlist.name}» исчезнет из библиотеки. '
          'Скачанные треки останутся.',
      actionLabel: 'Удалить',
      onAction: () => Navigator.pop(sheetContext, true),
      children: const [],
    ),
  );
  if (confirmed != true || !context.mounted) return;
  Navigator.of(context).pop();
  await PlayerController.instance.deletePlaylist(playlist.id);
}

Widget _playlistArtworkFallback({
  required bool isFavorites,
  required bool isDownloads,
  required bool isOffline,
  required Color color,
}) {
  return Container(
    width: 72,
    height: 72,
    decoration: BoxDecoration(
      color: color.withValues(alpha: .85),
      gradient: isFavorites
          ? favoritesGradient
          : isOffline
              ? offlineGradient
              : isDownloads
                  ? downloadsGradient
                  : null,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Icon(
      isFavorites
          ? Icons.favorite_rounded
          : isOffline
              ? Icons.auto_awesome_rounded
              : isDownloads
                  ? Icons.download_rounded
                  : Icons.queue_music_rounded,
      color: Colors.white,
      size: 34,
    ),
  );
}
