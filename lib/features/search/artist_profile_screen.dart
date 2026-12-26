import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/data/api/flowly_api_service.dart';
import '../../core/data/deezer/deezer_service.dart';
import '../player/player_controller.dart';
import '../artist/popular_tracks.dart';

class ArtistProfileScreen extends StatefulWidget {
  const ArtistProfileScreen({
    super.key,
    required this.artist,
    required this.onOpenArtist,
    required this.onOpenAlbum,
    required this.onBack,
  });

  final Map<String, dynamic> artist;
  final ValueChanged<Map<String, dynamic>> onOpenArtist;
  final ValueChanged<Map<String, dynamic>> onOpenAlbum;
  final VoidCallback onBack;

  @override
  State<ArtistProfileScreen> createState() => _ArtistProfileScreenState();
}

class _ArtistProfileScreenState extends State<ArtistProfileScreen> {
  late Map<String, dynamic> _artist;
  List<DeezerTrackData> _tracks = const [];
  List<Map<String, dynamic>> _albums = const [];
  List<Map<String, dynamic>> _similar = const [];
  bool _loading = true;
  bool _following = false;
  String? _error;

  int get _artistId => (_artist['id'] as num?)?.toInt() ?? 0;
  String get _name => (_artist['name'] ?? 'Исполнитель').toString();
  String get _picture => (_artist['picture_xl'] ??
          _artist['picture_big'] ??
          _artist['picture_medium'] ??
          _artist['picture'] ??
          '').toString();

  @override
  void initState() {
    super.initState();
    _artist = Map<String, dynamic>.from(widget.artist);
    PlayerController.instance.addListener(_syncFavoriteState);
    _following = PlayerController.instance.isArtistFavorite(_name);
    _loadProfile();
  }

  void _syncFavoriteState() {
    final favorite = PlayerController.instance.isArtistFavorite(_name);
    if (mounted && favorite != _following) {
      setState(() => _following = favorite);
    }
  }

  @override
  void dispose() {
    PlayerController.instance.removeListener(_syncFavoriteState);
    super.dispose();
  }

  Future<void> _loadProfile() async {
    setState(() { _loading = true; _error = null; });
    try {
      final id = _artistId;
      if (id <= 0) throw const DeezerApiException('Invalid artist id');
      final values = await Future.wait<Object>([
        DeezerService.instance.fetchArtistDetails(id),
        DeezerService.instance.fetchArtistTracks(id, limit: 50),
        DeezerService.instance.fetchArtistAlbums(id, limit: 50).catchError((_) => <Map<String, dynamic>>[]),
        DeezerService.instance.fetchRelatedArtists(id, limit: 12).catchError((_) => <Map<String, dynamic>>[]),
      ]);
      if (!mounted) return;
      setState(() {
        _artist = {..._artist, ...(values[0] as Map<String, dynamic>)};
        _tracks = values[1] as List<DeezerTrackData>;
        _albums = values[2] as List<Map<String, dynamic>>;
        _similar = values[3] as List<Map<String, dynamic>>;
        _loading = false;
      });
      _syncFavoriteState();
    } catch (_) {
      if (!mounted) return;
      setState(() { _loading = false; _error = 'Не удалось загрузить профиль исполнителя.'; });
    }
  }

  PlayerTrack _toPlayerTrack(DeezerTrackData item) => PlayerTrack(
        title: item.title,
        artist: item.artist,
        album: item.album,
        color: const Color(0xFF343943),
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
      );

  String _formatFans(dynamic value) {
    final count = value is num ? value.toInt() : int.tryParse('$value') ?? 0;
    if (count <= 0) return 'Исполнитель';
    if (count >= 1000000) return '${(count / 1000000).toStringAsFixed(1).replaceAll('.0', '')} млн слушателей';
    if (count >= 1000) return '${(count / 1000).toStringAsFixed(1).replaceAll('.0', '')} тыс. слушателей';
    return '$count слушателей';
  }

  Future<void> _toggleFollowing() async {
    final next = !_following;
    final favorites = List<String>.from(PlayerController.instance.favoriteArtists);
    favorites.removeWhere((item) => item.toLowerCase() == _name.toLowerCase());
    if (next && _name.trim().isNotEmpty) favorites.insert(0, _name.trim());

    setState(() => _following = next);
    await PlayerController.instance.setFavoriteArtists(favorites);

    final api = FlowLyApiService.instance;
    if (!api.isConfigured) return;
    try {
      final preferences = await api.fetchDiscoveryPreferences();
      final excluded = (preferences['excluded_tags'] as List? ?? const [])
          .whereType<String>()
          .toList(growable: false);
      await api.saveDiscoveryPreferences(
        preferredArtists: favorites,
        excludedTags: excluded,
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Исполнитель сохранён на устройстве, но не удалось синхронизировать рекомендации.'),
          ),
        );
      }
    }
  }

  Future<void> _shareArtist() async {
    final link = (_artist['link'] ?? 'https://www.deezer.com/artist/$_artistId').toString();
    await SharePlus.instance.share(ShareParams(text: '$_name — $link'));
  }

  Widget _heading(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 26, 20, 12),
        child: Text(
          text,
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
        ),
      );

  Widget _albumRow() {
    if (_albums.isEmpty) return const _EmptySection(label: 'Альбомы не найдены');
    return SizedBox(
      height: 150 + 48 * _textScale,
      child: ListView.separated(
        key: const ValueKey('artist-albums'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: _albums.length,
        separatorBuilder: (_, __) => const SizedBox(width: 14),
        itemBuilder: (context, index) {
          final album = _albums[index];
          final cover = (album['cover_xl'] ?? album['cover_big'] ?? album['cover_medium'] ?? album['cover'] ?? '').toString();
          final year = (album['release_date'] ?? '').toString().split('-').first;
          const placeholder = ColoredBox(color: Color(0xFF252830), child: Icon(Icons.album_outlined));
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => widget.onOpenAlbum(album),
            child: SizedBox(
              width: 144,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: SizedBox.square(
                      dimension: 144,
                      child: cover.isEmpty
                          ? placeholder
                          : CachedNetworkImage(imageUrl: cover, fit: BoxFit.cover, memCacheWidth: 432),
                    ),
                  ),
                  const SizedBox(height: 7),
                  Text((album['title'] ?? '').toString(), maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                  Text(year.isEmpty ? 'Альбом' : year, maxLines: 1,
                      style: const TextStyle(color: Colors.white54, fontSize: 11)),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  double get _textScale =>
      (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(1.0, 2.0);

  Widget _similarArtists() {
    if (_similar.isEmpty) return const _EmptySection(label: 'Похожие исполнители не найдены');
    return SizedBox(
      height: 104 + 40 * _textScale,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: _similar.length,
        separatorBuilder: (_, __) => const SizedBox(width: 16),
        itemBuilder: (context, index) {
          final item = _similar[index];
          final picture = (item['picture_medium'] ?? item['picture'] ?? '').toString();
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => widget.onOpenArtist(item),
            child: SizedBox(width: 100, child: Column(children: [
              ClipOval(child: picture.isEmpty
                  ? const SizedBox(width: 92, height: 92, child: ColoredBox(color: Color(0xFF252830), child: Icon(Icons.person_outline)))
                  : CachedNetworkImage(imageUrl: picture, width: 92, height: 92, fit: BoxFit.cover)),
              const SizedBox(height: 8),
              Text((item['name'] ?? '').toString(), maxLines: 2, textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
            ])),
          );
        },
      ),
    );
  }

  Widget _header(BuildContext context) {
    const background = Color(0xFF08090B);
    final size = MediaQuery.sizeOf(context);
    final top = MediaQuery.paddingOf(context).top;
    final height = (size.width * 1.05).clamp(300.0, 460.0);
    final roundButton = IconButton.styleFrom(
      backgroundColor: Colors.black54,
      foregroundColor: Colors.white,
      fixedSize: const Size(48, 48),
    );
    return SizedBox(
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (_picture.isEmpty)
            const ColoredBox(color: Color(0xFF24272D), child: Icon(Icons.person, size: 96, color: Colors.white38))
          else
            CachedNetworkImage(imageUrl: _picture, fit: BoxFit.cover, alignment: Alignment.topCenter),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [.45, 1],
                colors: [Color(0x00000000), background],
              ),
            ),
          ),
          Positioned(
            left: 14,
            top: top + 12,
            child: IconButton(
              tooltip: 'Назад',
              onPressed: widget.onBack,
              style: roundButton,
              icon: const Icon(Icons.arrow_back_rounded),
            ),
          ),
          Positioned(
            right: 14,
            top: top + 12,
            child: PopupMenuButton<VoidCallback>(
              tooltip: 'Ещё',
              style: roundButton,
              icon: const Icon(Icons.more_vert_rounded),
              color: const Color(0xFF1A1C21),
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                PopupMenuItem(value: _shareArtist, child: const Text('Поделиться')),
                PopupMenuItem(value: _loadProfile, child: const Text('Обновить')),
              ],
            ),
          ),
          Positioned(
            left: 20,
            right: 20,
            bottom: 4,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Flexible(child: Text(_name, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w800))),
                  if (_artist['verified'] == true) ...[
                    const SizedBox(width: 8),
                    const Icon(Icons.verified_rounded, color: Colors.white, size: 22),
                  ],
                ]),
                const SizedBox(height: 4),
                Text(_formatFans(_artist['nb_fan']), style: const TextStyle(color: Colors.white60, fontSize: 14)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _actions() => Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
        child: Row(children: [
          Expanded(child: SizedBox(height: 50, child: FilledButton(
            onPressed: _toggleFollowing,
            style: FilledButton.styleFrom(
              backgroundColor: _following ? Colors.white : Colors.transparent,
              foregroundColor: _following ? Colors.black : Colors.white,
              side: _following ? null : const BorderSide(color: Colors.white54),
              shape: const StadiumBorder(),
            ),
            child: Text(_following ? 'Вы подписаны' : 'Подписаться',
                style: const TextStyle(fontWeight: FontWeight.w800)),
          ))),
          const SizedBox(width: 14),
          SizedBox(width: 50, height: 50, child: OutlinedButton(
            onPressed: _shareArtist,
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              side: const BorderSide(color: Colors.white38),
              shape: const CircleBorder(),
              padding: EdgeInsets.zero,
            ),
            child: const Icon(Icons.share_outlined, size: 20),
          )),
        ]),
      );

  List<Widget> _sections() {
    if (_loading) {
      return const [Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()))];
    }
    if (_error != null) {
      return [
        const SizedBox(height: 24),
        Center(child: Text(_error!, style: const TextStyle(color: Colors.white60))),
        Center(child: TextButton(onPressed: _loadProfile, child: const Text('Повторить'))),
      ];
    }
    return [
      if (_tracks.isEmpty)
        const _EmptySection(label: 'Популярные треки не найдены')
      else
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
          child: PopularTracks(tracks: _tracks.map(_toPlayerTrack).toList()),
        ),
      _heading('Альбомы'),
      _albumRow(),
      _heading('Похожие исполнители'),
      _similarArtists(),
    ];
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
        onRefresh: _loadProfile,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 28),
          children: [
            _header(context),
            _actions(),
            ..._sections(),
          ],
        ),
      );
}

class _EmptySection extends StatelessWidget {
  const _EmptySection({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 36),
    child: Center(child: Text(label, style: const TextStyle(color: Colors.white54))),
  );
}
