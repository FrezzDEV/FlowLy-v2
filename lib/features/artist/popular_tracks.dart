import 'dart:math';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../core/data/metadata/track_metadata.dart';
import '../library/playlist_sheets.dart';
import '../player/player_controller.dart';
import '../search/track_badges.dart';

String trackLength(Duration duration) =>
    '${duration.inMinutes}:${(duration.inSeconds % 60).toString().padLeft(2, '0')}';

/// The best-known songs on an artist profile, three to a page that is swiped
/// sideways, with the full list behind "Смотреть все".
class PopularTracks extends StatelessWidget {
  const PopularTracks({super.key, required this.tracks});

  static const preview = 3;

  final List<PlayerTrack> tracks;

  static double _rowHeight(BuildContext context) =>
      72 * (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(1.0, 2.0);

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Топ треков',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                ),
              ),
              if (tracks.length > preview)
                OutlinedButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => PopularTracksScreen(tracks: tracks),
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    shape: const StadiumBorder(),
                    visualDensity: VisualDensity.compact,
                  ),
                  child: const Text('Смотреть все'),
                ),
            ],
          ),
          const SizedBox(height: 6),
          _TrackPages(tracks: tracks, rowHeight: _rowHeight(context)),
        ],
      );
}

class _TrackPages extends StatefulWidget {
  const _TrackPages({required this.tracks, required this.rowHeight});

  final List<PlayerTrack> tracks;
  final double rowHeight;

  @override
  State<_TrackPages> createState() => _TrackPagesState();
}

class _TrackPagesState extends State<_TrackPages> {
  // Less than a whole width, so the next page shows that it can be swiped to.
  late final PageController _controller = PageController(
    viewportFraction: widget.tracks.length > PopularTracks.preview ? .86 : 1,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const preview = PopularTracks.preview;
    final tracks = widget.tracks;
    return SizedBox(
      height: widget.rowHeight * min(preview, tracks.length),
      child: PageView.builder(
        key: const ValueKey('top-tracks-pages'),
        controller: _controller,
        padEnds: false,
        itemCount: (tracks.length / preview).ceil(),
        itemBuilder: (context, page) => Padding(
          padding: const EdgeInsets.only(right: 8),
          child: Column(
            children: [
              for (final track in tracks.skip(page * preview).take(preview))
                SizedBox(
                  height: widget.rowHeight,
                  child: PopularTrackRow(track: track, queue: tracks),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class PopularTracksScreen extends StatelessWidget {
  const PopularTracksScreen({super.key, required this.tracks});

  final List<PlayerTrack> tracks;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: const Color(0xFF08090B),
        appBar: AppBar(
          backgroundColor: const Color(0xFF08090B),
          surfaceTintColor: Colors.transparent,
          title: const Text('Топ треков'),
        ),
        body: ListView.builder(
          // Room for the mini player at the bottom.
          padding: const EdgeInsets.fromLTRB(20, 4, 8, 28),
          itemCount: tracks.length,
          itemBuilder: (context, index) => PopularTrackRow(
            track: tracks[index],
            queue: tracks,
            showLength: true,
          ),
        ),
      );
}

class PopularTrackRow extends StatelessWidget {
  const PopularTrackRow({
    super.key,
    required this.track,
    required this.queue,
    this.showLength = false,
  });

  final PlayerTrack track;
  final List<PlayerTrack> queue;
  final bool showLength;

  @override
  Widget build(BuildContext context) {
    const placeholder = ColoredBox(
      color: Color(0xFF252830),
      child: Icon(Icons.music_note_rounded, color: Colors.white54),
    );
    final url = track.imageUrl;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: SizedBox(
          width: 52,
          height: 52,
          child: url == null || url.isEmpty
              ? placeholder
              : CachedNetworkImage(
                  imageUrl: url,
                  fit: BoxFit.cover,
                  memCacheWidth: 156,
                  errorWidget: (_, __, ___) => placeholder,
                ),
        ),
      ),
      title: Text(
        track.title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
      subtitle: ListenableBuilder(
        listenable: TrackMetadataService.instance,
        builder: (context, _) => BadgedSubtitle(
          track: track,
          text: [
            TrackMetadataService.instance.artistLine(track),
            if (showLength) trackLength(track.duration),
          ].join(' • '),
          style: const TextStyle(color: Colors.white60, fontSize: 13),
        ),
      ),
      trailing: IconButton(
        tooltip: 'Добавить в плейлист',
        icon: const Icon(Icons.more_vert_rounded, color: Colors.white70),
        onPressed: () => showSaveTrackToPlaylistSheet(context, track),
      ),
      onTap: () =>
          PlayerController.instance.playTrack(track, queue: queue),
      onLongPress: () => showSaveTrackToPlaylistSheet(context, track),
    );
  }
}
