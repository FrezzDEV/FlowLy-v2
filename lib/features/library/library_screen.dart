import '../../core/ui/library_gradients.dart';
import 'dart:io';

import 'package:flutter/material.dart';

import '../rooms/room_screen.dart';
import '../../core/theme/flowly_accent.dart';
import '../../core/ui/flowly_skeleton.dart';
import '../../navigation/circle_reveal_route.dart';
import '../player/player_controller.dart';
import '../player/draggable_player.dart';
import 'catalog_collection_screen.dart';
import 'artist_profile_screen.dart';
import 'playlist_detail_screen.dart';
import 'playlist_sheets.dart';

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  int _category = 0;

  @override
  Widget build(BuildContext context) {
    final controller = PlayerController.instance;
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final favorites = controller.playlistById(
          PlayerController.favoritesPlaylistId,
        )!;
        final downloads = controller.playlistById(
          PlayerController.downloadsPlaylistId,
        )!;
        final customPlaylists = controller.playlists
            .where((playlist) => !playlist.isSystem && !playlist.id.startsWith('saved_album_'))
            .toList();
        final savedAlbums = controller.playlists
            .where((playlist) => playlist.id.startsWith('saved_album_'))
            .toList();

        final tracksByArtist = <String, List<PlayerTrack>>{};
        final tracksByAlbum = <String, List<PlayerTrack>>{};
        for (final track in PlayerController.catalog) {
          final artistKey =
              track.deezerArtistId?.toString() ?? track.artist.toLowerCase();
          final albumKey = track.deezerAlbumId?.toString() ??
              '${track.album.toLowerCase()}|${track.artist.toLowerCase()}';
          tracksByArtist.putIfAbsent(artistKey, () => []).add(track);
          tracksByAlbum.putIfAbsent(albumKey, () => []).add(track);
        }
        final artists = tracksByArtist.keys.toList()
          ..sort((a, b) => tracksByArtist[a]!.first.artist
              .compareTo(tracksByArtist[b]!.first.artist));
        final albums = tracksByAlbum.keys.toList()
          ..sort((a, b) => tracksByAlbum[a]!.first.album
              .compareTo(tracksByAlbum[b]!.first.album));

        return SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
            children: [
              const Text(
                'Библиотека',
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -.5,
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  _FilterChip(
                    label: 'Плейлисты',
                    selected: _category == 0,
                    onTap: () => setState(() => _category = 0),
                  ),
                  _FilterChip(
                    label: 'Исполнители',
                    selected: _category == 1,
                    onTap: () => setState(() => _category = 1),
                  ),
                  _FilterChip(
                    label: 'Альбомы',
                    selected: _category == 2,
                    onTap: () => setState(() => _category = 2),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              if (_category == 0) ...[
                const Text(
                  'Твоя музыка',
                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                _LibraryRow(
                  Icons.favorite_rounded,
                  const Color(0xFF7D376F),
                  favorites.name,
                  '${favorites.tracks.length} треков',
                  gradient: favoritesGradient,
                  useSkeletonWhenNoImage: false,
                  onTapAt: (position) => _openPlaylist(
                    context,
                    PlayerController.favoritesPlaylistId,
                    position,
                  ),
                ),
                _LibraryRow(
                  Icons.download_rounded,
                  const Color(0xFF32664E),
                  downloads.name,
                  '${downloads.tracks.length} треков',
                  gradient: downloadsGradient,
                  useSkeletonWhenNoImage: false,
                  onTapAt: (position) => _openPlaylist(
                    context,
                    PlayerController.downloadsPlaylistId,
                    position,
                  ),
                ),
                _LibraryRow(
                  Icons.auto_awesome_rounded,
                  const Color(0xFFFF5F6D),
                  'Офлайн-рекомендации',
                  '${controller.playlistById(PlayerController.offlinePlaylistId)?.tracks.length ?? 0} треков',
                  gradient: offlineGradient,
                  useSkeletonWhenNoImage: false,
                  onTapAt: (position) => _openPlaylist(
                    context,
                    PlayerController.offlinePlaylistId,
                    position,
                  ),
                ),
                _LibraryRow(
                  Icons.download_for_offline_rounded,
                  const Color(0xFF34383F),
                  'Скачать рекомендации',
                  controller.offlineStatus ?? 'Запас музыки для офлайна',
                  useSkeletonWhenNoImage: false,
                  onTap: () => controller.isSavingOffline
                      ? controller.cancelOfflineDownload()
                      : controller.downloadRecommendations(),
                ),
                _LibraryRow(
                  Icons.playlist_add_check_rounded,
                  const Color(0xFF34383F),
                  'Перенести плейлист',
                  'Из YouTube Music, Deezer и других',
                  useSkeletonWhenNoImage: false,
                  onTap: () => showImportPlaylistDialog(context),
                ),
                _LibraryRow(
                  Icons.groups_rounded,
                  const Color(0xFF34383F),
                  'Слушать вместе',
                  'Комната для друзей и общая очередь',
                  onTap: () {
                    draggablePlayerKey.currentState?.close();
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                          builder: (_) => const RoomScreen()),
                    );
                  },
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Мои плейлисты',
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Text(
                      '${customPlaylists.length}',
                      style: const TextStyle(color: Colors.white54),
                    ),
                  ],
                ),
                if (customPlaylists.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 20),
                    child: Text(
                      'Созданные тобой подборки появятся здесь.',
                      style: TextStyle(color: Colors.white60, height: 1.4),
                    ),
                  ),
                for (final playlist in customPlaylists)
                  _LibraryRow(
                    Icons.queue_music_rounded,
                    playlist.tracks.isNotEmpty
                        ? playlist.tracks.first.color
                        : const Color(0xFF275F7D),
                    playlist.name,
                    '${playlist.tracks.length} треков',
                    imagePath: playlist.coverPath,
                    isBookmarked: playlist.isBookmarked,
                    useSkeletonWhenNoImage: false,
                    onTapAt: (position) =>
                        _openPlaylist(context, playlist.id, position),
                  ),
                _LibraryRow(
                  Icons.add_rounded,
                  const Color(0xFF34383F),
                  'Добавить плейлист',
                  'Создать свою подборку',
                  onTap: () async {
                    await showCreatePlaylistDialog(context);
                  },
                ),
              ] else if (_category == 1) ...[
                const Text(
                  'Исполнители',
                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                for (final artistKey in artists)
                  _LibraryRow(
                    Icons.person_rounded,
                    tracksByArtist[artistKey]!.first.color,
                    tracksByArtist[artistKey]!.first.artist,
                    '${tracksByArtist[artistKey]!.length} треков',
                    networkImageUrl:
                        tracksByArtist[artistKey]!.first.artistImageUrl ??
                        tracksByArtist[artistKey]!.first.imageUrl,
                    onTapAt: (position) => _openArtist(
                      context,
                      tracksByArtist[artistKey]!.first,
                      position,
                    ),
                  ),
              ] else ...[
                const Text(
                  'Альбомы',
                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                for (final albumKey in albums)
                  _LibraryRow(
                    Icons.album_rounded,
                    tracksByAlbum[albumKey]!.first.color,
                    tracksByAlbum[albumKey]!.first.album,
                    '${tracksByAlbum[albumKey]!.first.albumTrackCount ?? tracksByAlbum[albumKey]!.length} треков · ${tracksByAlbum[albumKey]!.first.artist}',
                    networkImageUrl: tracksByAlbum[albumKey]!.first.imageUrl,
                    onTapAt: (position) => _openCollection(
                      context,
                      tracksByAlbum[albumKey]!.first.album,
                      tracksByAlbum[albumKey]!,
                      position,
                      imageUrl: tracksByAlbum[albumKey]!.first.imageUrl,
                      trackCount: tracksByAlbum[albumKey]!.first.albumTrackCount,
                      albumId: tracksByAlbum[albumKey]!.first.deezerAlbumId,
                    ),
                  ),
                for (final album in savedAlbums)
                  _LibraryRow(
                    Icons.bookmark_rounded,
                    album.tracks.isNotEmpty ? album.tracks.first.color : const Color(0xFF343943),
                    album.name,
                    '${album.tracks.length} треков · сохранено',
                    networkImageUrl: album.tracks.isNotEmpty ? album.tracks.first.imageUrl : null,
                    onTapAt: (position) => _openCollection(
                      context, album.name, album.tracks, position,
                      imageUrl: album.tracks.isNotEmpty ? album.tracks.first.imageUrl : null,
                      albumId: int.tryParse(album.id.replaceFirst('saved_album_', '')),
                    ),
                  ),
              ],
            ],
          ),
        );
      },
    );
  }

  void _openPlaylist(
    BuildContext context,
    String playlistId,
    Offset tapPosition,
  ) {
    // Оставляем навигацию и мини-плеер в shell, но сворачиваем большой плеер.
    draggablePlayerKey.currentState?.close();
    final backButtonKey = GlobalKey();
    context.pushCircleReveal(
      page: PlaylistDetailScreen(
        playlistId: playlistId,
        backButtonKey: backButtonKey,
      ),
      tapPosition: tapPosition,
      backButtonKey: backButtonKey,
      backgroundColor: const Color(0xFF08090B),
    );
  }

  void _openArtist(BuildContext context, PlayerTrack track, Offset tapPosition) {
    final artistId = track.deezerArtistId;
    if (artistId == null) {
      _openCollection(context, track.artist, [track], tapPosition,
          imageUrl: track.artistImageUrl ?? track.imageUrl);
      return;
    }
    final backButtonKey = GlobalKey();
    context.pushCircleReveal(
      page: ArtistProfileScreen(artistId: artistId, fallbackTrack: track),
      tapPosition: tapPosition,
      backButtonKey: backButtonKey,
      backgroundColor: const Color(0xFF08090B),
    );
  }

  void _openCollection(
    BuildContext context,
    String title,
    List<PlayerTrack> tracks,
    Offset tapPosition, {
    String? imageUrl,
    int? trackCount,
    int? albumId,
  }) {
    final backButtonKey = GlobalKey();
    context.pushCircleReveal(
      page: CatalogCollectionScreen(
        title: title,
        tracks: tracks,
        imageUrl: imageUrl,
        trackCount: trackCount,
        albumId: albumId,
        backButtonKey: backButtonKey,
      ),
      tapPosition: tapPosition,
      backButtonKey: backButtonKey,
      backgroundColor: const Color(0xFF08090B),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Chip(
          label: Text(label),
          backgroundColor: selected
              ? FlowLyAccent.color.withValues(alpha: .18)
              : const Color(0xFF1A1C20),
          side: BorderSide(
            color: selected ? FlowLyAccent.color : Colors.white12,
          ),
        ),
      );
}

class _LibraryRow extends StatelessWidget {
  const _LibraryRow(
    this.icon,
    this.color,
    this.title,
    this.subtitle, {
    this.onTap,
    this.onTapAt,
    this.imagePath,
    this.networkImageUrl,
    this.useSkeletonWhenNoImage = false,
    this.isBookmarked = false,
    this.gradient,
  }) : assert(onTap != null || onTapAt != null);

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  final ValueChanged<Offset>? onTapAt;
  final String? imagePath;
  final String? networkImageUrl;
  final bool useSkeletonWhenNoImage;
  final bool isBookmarked;
  final Gradient? gradient;

  @override
  Widget build(BuildContext context) {
    Offset? tapPosition;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (details) => tapPosition = details.globalPosition,
      onTap: () {
        if (onTapAt != null) {
          onTapAt!(tapPosition ?? Offset(
            MediaQuery.sizeOf(context).width / 2,
            MediaQuery.sizeOf(context).height / 2,
          ));
        } else {
          onTap?.call();
        }
      },
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
        leading: Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            color: color,
            gradient: gradient,
            borderRadius: BorderRadius.circular(14),
          ),
          child: networkImageUrl != null && networkImageUrl!.isNotEmpty
              ? ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Image.network(
                    networkImageUrl!,
                    width: 52,
                    height: 52,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Icon(icon, size: 27, color: Colors.white),
                  ),
                )
              : imagePath == null
              ? (useSkeletonWhenNoImage
                  ? const FlowLyArtworkSkeleton(size: 52, radius: 14)
                  : Icon(icon, size: 27, color: Colors.white))
              : ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Image.file(
                    File(imagePath!),
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => useSkeletonWhenNoImage
                        ? const FlowLyArtworkSkeleton(size: 52, radius: 14)
                        : Icon(icon, size: 27, color: Colors.white),
                  ),
                ),
        ),
        title: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          subtitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Colors.white54),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isBookmarked)
              const Padding(
                padding: EdgeInsets.only(right: 8),
                child: Icon(Icons.bookmark_rounded, color: Colors.white70, size: 18),
              ),
            const Icon(Icons.chevron_right_rounded, color: Colors.white38),
          ],
        ),
      ),
    );
  }
}
