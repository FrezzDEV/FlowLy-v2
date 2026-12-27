import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../core/theme/flowly_accent.dart';
import '../player/player_controller.dart';

/// What the picker shows before anything is typed: the chosen artists, then
/// the ones listened to, then the popular ones.
List<Map<String, dynamic>> suggestedArtists({
  required List<Map<String, dynamic>> chosen,
  required List<PlayerTrack> history,
  required List<Map<String, dynamic>> popular,
}) {
  final seen = <String>{};
  return [
    ...chosen,
    for (final track in history)
      <String, dynamic>{
        'name': track.artist.split(',').first.trim(),
        'picture_medium': track.artistImageUrl,
      },
    ...popular,
  ].where((item) {
    final name = '${item['name'] ?? ''}'.trim().toLowerCase();
    return name.isNotEmpty && seen.add(name);
  }).toList();
}

/// Round avatars, three in a row.
class ArtistGrid extends StatelessWidget {
  const ArtistGrid({
    super.key,
    required this.artists,
    required this.selected,
    required this.onTap,
  });

  final List<Map<String, dynamic>> artists;
  final List<String> selected;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) => GridView.builder(
        padding: const EdgeInsets.only(top: 8),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          mainAxisSpacing: 14,
          crossAxisSpacing: 14,
          childAspectRatio: .76,
        ),
        itemCount: artists.length,
        itemBuilder: (context, index) {
          final item = artists[index];
          final name = '${item['name'] ?? ''}';
          final picture =
              '${item['picture_medium'] ?? item['picture_big'] ?? item['picture'] ?? ''}';
          final chosen = selected.contains(name);
          const placeholder = ColoredBox(
            color: Color(0xFF292C32),
            child: Icon(Icons.person, color: Colors.white70, size: 34),
          );
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onTap(name),
            child: Column(
              children: [
                AspectRatio(
                  aspectRatio: 1,
                  child: Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        width: 2.5,
                        color:
                            chosen ? FlowLyAccent.color : Colors.transparent,
                      ),
                    ),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        ClipOval(
                          child: picture.isEmpty
                              ? placeholder
                              : CachedNetworkImage(
                                  imageUrl: picture,
                                  fit: BoxFit.cover,
                                  memCacheWidth: 300,
                                  placeholder: (_, __) => placeholder,
                                  errorWidget: (_, __, ___) => placeholder,
                                ),
                        ),
                        if (chosen)
                          Align(
                            alignment: Alignment.bottomRight,
                            child: Icon(Icons.check_circle_rounded,
                                color: FlowLyAccent.color, size: 26),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: chosen ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          );
        },
      );
}
