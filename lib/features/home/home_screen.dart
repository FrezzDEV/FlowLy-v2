import '../../core/theme/flowly_ui.dart';
import '../../core/ui/library_gradients.dart';
import '../../core/ui/press_scale.dart';
import 'package:flutter/material.dart';

import '../../core/theme/flowly_accent.dart';
import '../../core/ui/flowly_skeleton.dart';

import '../../navigation/circle_reveal_route.dart';
import '../player/player_controller.dart';
import '../library/playlist_detail_screen.dart';
import '../player/draggable_player.dart';
import 'new_releases.dart';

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
          for (final section in FlowLyUi.style.value.homeSections)
            ..._section(context, section),
        ],
        ),
      ),
    );
  }

  List<Widget> _section(BuildContext context, String section) =>
      switch (section) {
        'recent' => [
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              sliver: SliverToBoxAdapter(
                  child: _sectionTitle(_title('recent', 'Недавние'))),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
              sliver: SliverToBoxAdapter(child: _quickGrid()),
            ),
          ],
        // Not const: a rebuild lets it notice new favorite artists.
        // ignore: prefer_const_constructors
        'releases' => [SliverToBoxAdapter(child: NewReleasesSection())],
        'popular' => [_spaced(_popularSection())],
        'mix' => [_spaced(_mixSection())],
        'history' => [_spaced(_recentSection(context))],
        _ => const [],
      };

  Widget _spaced(Widget child) => SliverPadding(
        padding: const EdgeInsets.only(bottom: 28),
        sliver: SliverToBoxAdapter(child: child),
      );

  String _title(String section, String fallback) =>
      FlowLyUi.style.value.titles[section] ?? fallback;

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
      final ui = FlowLyUi.style.value;
      final columns = ui.recentColumns;
      final tile =
          (constraints.maxWidth - spacing * (columns - 1)) / columns - .01;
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
                child: PressScale(
                  builder: (onHighlightChanged) => Material(
                  color: ui.surface,
                  borderRadius: BorderRadius.circular(ui.tileRadius),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onHighlightChanged: onHighlightChanged,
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
                          backgroundColor: FlowLyUi.background,
                        );
                      } else {
                        PlayerController.instance.playTrack(recentTracks[i - 2]);
                      }
                    },
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (i < 2)
                          DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: i == 0
                                  ? favoritesGradient
                                  : downloadsGradient,
                            ),
                            child: Icon(
                              i == 0
                                  ? Icons.favorite_rounded
                                  : Icons.download_rounded,
                              size: 34,
                              color: Colors.white,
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
                        Positioned.fill(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Colors.transparent,
                                  Color(i < 2 ? 0x66000000 : 0xD9000000),
                                ],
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
            ),
        ],
      );
    });
  }

  Widget _popularSection() {
    final tracks = PlayerController.instance.popularTracks;
    if (tracks.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Text(
            _title('popular', 'Популярное'),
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
    final player = PlayerController.instance;
    final tracks = player.recommendations.take(10).toList();
    if (tracks.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Text(
            _title('mix', 'Для тебя'),
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
          ),
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: 204,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            scrollDirection: Axis.horizontal,
            itemCount: tracks.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final track = tracks[index];
              return SizedBox(
                width: 154,
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => player.playTrack(track),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: track.imageUrl == null
                            ? const FlowLyArtworkSkeleton(size: 154, radius: 16)
                            : Image.network(
                                track.imageUrl!,
                                width: 154,
                                height: 154,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) =>
                                    const FlowLyArtworkSkeleton(size: 154, radius: 16),
                              ),
                      ),
                      const SizedBox(height: 7),
                      Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                      Text(
                        track.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, color: _muted),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _recentSection(BuildContext context) {
    final songs = PlayerController.instance.recentlyPlayed;
    if (songs.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: _sectionTitle(_title('history', 'Недавно прослушано')),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 188,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            scrollDirection: Axis.horizontal,
            itemCount: songs.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final song = songs[index];
              return SizedBox(
                width: 142,
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => PlayerController.instance.playTrack(song),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: song.imageUrl == null
                            ? const FlowLyArtworkSkeleton(size: 142, radius: 14)
                            : Image.network(
                                song.imageUrl!,
                                width: 142,
                                height: 142,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) =>
                                    const FlowLyArtworkSkeleton(size: 142, radius: 14),
                              ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        song.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                      ),
                      Text(
                        song.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: _muted, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
