import 'package:flutter/material.dart';

import '../../core/theme/flowly_accent.dart';
import '../../core/ui/flowly_skeleton.dart';

import '../../navigation/circle_reveal_route.dart';
import '../player/player_controller.dart';
import '../library/playlist_detail_screen.dart';
import '../library/playlist_sheets.dart';
import '../player/draggable_player.dart';

const _muted = Color(0xFFA5A6AC);

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: PlayerController.instance,
      builder: (context, _) => SafeArea(
        bottom: false,
        child: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
            sliver: SliverToBoxAdapter(child: _header()),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            sliver: SliverToBoxAdapter(child: _sectionTitle('Недавние')),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
            sliver: SliverToBoxAdapter(child: _quickGrid()),
          ),
          SliverPadding(
            padding: const EdgeInsets.only(bottom: 28),
            sliver: SliverToBoxAdapter(child: _popularSection()),
          ),
          SliverPadding(
            padding: const EdgeInsets.only(bottom: 28),
            sliver: SliverToBoxAdapter(child: _mixSection()),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
            sliver: SliverToBoxAdapter(child: _recentSection(context)),
          ),
        ],
        ),
      ),
    );
  }

  Widget _header() {
    return Row(
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: FlowLyAccent.color,
            borderRadius: BorderRadius.circular(13),
          ),
          child: Icon(
            Icons.graphic_eq_rounded,
            color: FlowLyAccent.color.computeLuminance() > .55
                ? const Color(0xFF11130D)
                : Colors.white,
            size: 25,
          ),
        ),
        const SizedBox(width: 10),
        const Text(
          'Flow',
          style: TextStyle(
            fontSize: 25,
            fontWeight: FontWeight.w800,
            letterSpacing: -.8,
          ),
        ),
        Text(
          'Ly',
          style: TextStyle(
            fontSize: 25,
            fontWeight: FontWeight.w800,
            color: FlowLyAccent.color,
            letterSpacing: -.8,
          ),
        ),

      ],
    );
  }

  Widget _sectionTitle(String title, {String? action, VoidCallback? onAction}) => Row(
    children: [
      Text(title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700, letterSpacing: -.4)),
      const Spacer(),
      if (action != null) TextButton(onPressed: onAction, child: Text(action, style: const TextStyle(color: _muted, fontSize: 14))),
    ],
  );

  Widget _quickGrid() {
    final recentTracks =
        PlayerController.instance.recentlyPlayed.take(7).toList();
    final count = recentTracks.length + 2;
    return LayoutBuilder(builder: (context, constraints) {
      const spacing = 10.0;
      final tile = (constraints.maxWidth - spacing * 2) / 3;
      Offset? tapPosition;
      return Wrap(
        spacing: spacing,
        runSpacing: spacing,
        children: [
          for (var i = 0; i < count; i++)
            SizedBox(
              width: tile,
              child: AspectRatio(
                aspectRatio: 1.06,
                child: Material(
                  color: const Color(0xFF17191D),
                  borderRadius: BorderRadius.circular(14),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTapDown: (details) => tapPosition = details.globalPosition,
                    onTap: () {
                      if (i < 2) {
                        final playlistId = i == 0
                            ? PlayerController.favoritesPlaylistId
                            : PlayerController.downloadsPlaylistId;
                        draggablePlayerKey.currentState?.close();
                        final backButtonKey = GlobalKey();
                        context.pushCircleReveal(
                          page: PlaylistDetailScreen(
                            playlistId: playlistId,
                            backButtonKey: backButtonKey,
                          ),
                          tapPosition: tapPosition ??
                              Offset(
                                MediaQuery.sizeOf(context).width / 2,
                                MediaQuery.sizeOf(context).height / 2,
                              ),
                          backButtonKey: backButtonKey,
                          backgroundColor: const Color(0xFF08090B),
                        );
                      } else {
                        PlayerController.instance.playTrack(recentTracks[i - 2]);
                      }
                    },
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (i < 2)
                          ColoredBox(
                            color: i == 0
                                ? const Color(0xFF382337)
                                : const Color(0xFF20382D),
                            child: Icon(
                              i == 0
                                  ? Icons.favorite_rounded
                                  : Icons.download_rounded,
                              size: 34,
                              color: Colors.white54,
                            ),
                          )
                        else if (recentTracks[i - 2].imageUrl != null)
                          Image.network(
                            recentTracks[i - 2].imageUrl!,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) =>
                                const FlowLySkeletonBlock(radius: 14),
                          )
                        else
                          const FlowLySkeletonBlock(radius: 14),
                        const Positioned.fill(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [Colors.transparent, Color(0xD9000000)],
                              ),
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Text(
                                i == 0
                                    ? 'Избранное'
                                    : i == 1
                                        ? 'Загрузки'
                                        : recentTracks[i - 2].title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  height: 1.15,
                                ),
                              ),
                              if (i >= 2)
                                Text(
                                  recentTracks[i - 2].artist,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Colors.white70, fontSize: 10),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
    });
  }

  Widget _popularSection() {
    final tracks = PlayerController.catalog.take(8).toList();
    if (tracks.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 20),
          child: Text(
            'Популярное',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
          ),
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: 172,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            scrollDirection: Axis.horizontal,
            itemCount: tracks.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final track = tracks[index];
              return GestureDetector(
                onTap: () => PlayerController.instance.playTrack(track),
                child: SizedBox(
                  width: 172,
                  height: 172,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: track.imageUrl == null
                              ? const FlowLySkeletonBlock(radius: 18)
                              : Image.network(
                                  track.imageUrl!,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) =>
                                      const FlowLySkeletonBlock(radius: 18),
                                ),
                        ),
                        const Positioned.fill(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Colors.transparent,
                                  Color(0xE6101114),
                                ],
                              ),
                            ),
                          ),
                        ),
                        Positioned(
                          left: 14,
                          right: 12,
                          bottom: 14,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                track.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 15,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                track.artist,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(color: _muted, fontSize: 13),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _mixSection() {
    final mixes = ['01', '02', '03', '04'];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Padding(padding: EdgeInsets.symmetric(horizontal: 20), child: Text('Для тебя', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700))),
      const SizedBox(height: 14),
      SizedBox(height: 172, child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        scrollDirection: Axis.horizontal,
        itemCount: mixes.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (_, i) => Container(
          width: 172,
          height: 172,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white.withValues(alpha: .10)),
          ),
          child: Stack(
            children: [
              const Positioned.fill(
                child: FlowLySkeletonBlock(radius: 16),
              ),
              const Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        Color(0xE6101114),
                      ],
                    ),
                  ),
                ),
              ),
              Align(
                alignment: Alignment.bottomLeft,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Мой микс\n${mixes[i]}',
                      style: const TextStyle(
                        fontSize: 16,
                        height: 1.25,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      )),
    ]);
  }

  Widget _recentSection(BuildContext context) {
    final songs = PlayerController.instance.recentlyPlayed.take(8).toList();
    if (songs.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle('Недавно прослушано'),
        const SizedBox(height: 8),
        for (final song in songs)
          ListTile(
            onTap: () => PlayerController.instance.playTrack(song),
            contentPadding: EdgeInsets.zero,
            leading: song.imageUrl == null
                ? const FlowLyArtworkSkeleton(size: 54, radius: 10)
                : ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.network(
                      song.imageUrl!,
                      width: 54,
                      height: 54,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) =>
                          const FlowLyArtworkSkeleton(size: 54, radius: 10),
                    ),
                  ),
            title: Text(
              song.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              song.artist,
              style: const TextStyle(color: _muted, fontSize: 13),
            ),
            trailing: PopupMenuButton<String>(
              tooltip: 'Действия с треком',
              icon: const Icon(Icons.more_vert_rounded, color: _muted),
              onSelected: (value) async {
                final player = PlayerController.instance;
                if (value == 'favorite') {
                  final favorites = player.playlistById(
                    PlayerController.favoritesPlaylistId,
                  );
                  final exists = favorites?.tracks.any(
                    (track) =>
                        track.title == song.title && track.artist == song.artist,
                  ) ?? false;
                  if (exists) {
                    await player.removeTrackFromPlaylist(
                      PlayerController.favoritesPlaylistId,
                      song,
                    );
                  } else {
                    await player.addTrackToPlaylist(
                      PlayerController.favoritesPlaylistId,
                      song,
                    );
                  }
                } else if (value == 'playlist') {
                  await showSaveTrackToPlaylistSheet(context, song);
                } else if (value == 'play') {
                  await player.playTrack(song);
                  draggablePlayerKey.currentState?.open();
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'favorite',
                  child: Text('Добавить / убрать из избранного'),
                ),
                PopupMenuItem(
                  value: 'playlist',
                  child: Text('Добавить / убрать в плейлисте'),
                ),
                PopupMenuItem(value: 'play', child: Text('Открыть плеер')),
              ],
            ),
          ),
      ],
    );
  }
}  }
}
