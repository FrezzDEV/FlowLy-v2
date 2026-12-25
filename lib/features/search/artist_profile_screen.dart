import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/data/api/flowly_api_service.dart';
import '../../core/data/deezer/deezer_service.dart';
import '../player/player_controller.dart';
import 'track_badges.dart';

enum _ArtistSection { tracks, albums, similar, about }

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
  _ArtistSection _section = _ArtistSection.tracks;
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

  Widget _sectionButton(String label, _ArtistSection section) {
    final selected = _section == section;
    return InkWell(
      onTap: () => setState(() => _section = section),
      child: Padding(
        padding: const EdgeInsets.only(right: 22, top: 14, bottom: 13),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, style: TextStyle(
              color: selected ? Colors.white : Colors.white54,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              fontSize: 13,
            )),
            const SizedBox(height: 8),
            Container(height: 2, width: selected ? 24 : 0, color: Colors.white),
          ],
        ),
      ),
    );
  }

  Widget _trackRow(DeezerTrackData item) {
    final track = _toPlayerTrack(item);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      minLeadingWidth: 50,
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: item.albumCoverUrl.isEmpty
            ? const SizedBox(width: 50, height: 50, child: ColoredBox(color: Color(0xFF252830), child: Icon(Icons.music_note_rounded, color: Colors.white54)))
            : CachedNetworkImage(imageUrl: item.albumCoverUrl, width: 50, height: 50, fit: BoxFit.cover, memCacheWidth: 150),
      ),
      title: Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
      subtitle: BadgedSubtitle(track: track, text: item.artist,
          style: const TextStyle(color: Colors.white54, fontSize: 12)),
      trailing: IconButton(
        tooltip: 'Слушать трек',
        onPressed: () => PlayerController.instance.playTrack(track),
        icon: const Icon(Icons.play_arrow_rounded, color: Colors.white70),
      ),
      onTap: () => PlayerController.instance.playTrack(track),
    );
  }

  Widget _albumGrid() {
    if (_albums.isEmpty) return const _EmptySection(label: 'Альбомы не найдены');
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: _albums.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2, crossAxisSpacing: 14, mainAxisSpacing: 18,
        childAspectRatio: 0.78,
      ),
      itemBuilder: (context, index) {
        final album = _albums[index];
        final cover = (album['cover_xl'] ?? album['cover_big'] ?? album['cover_medium'] ?? album['cover'] ?? '').toString();
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => widget.onOpenAlbum(album),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(width: double.infinity, child: cover.isEmpty
                  ? const ColoredBox(color: Color(0xFF252830), child: Icon(Icons.album_outlined))
                  : CachedNetworkImage(imageUrl: cover, fit: BoxFit.cover, memCacheWidth: 360)),
            )),
            const SizedBox(height: 7),
            Text((album['title'] ?? '').toString(), maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
            Text((album['release_date'] ?? 'Альбом').toString(), maxLines: 1,
                style: const TextStyle(color: Colors.white54, fontSize: 11)),
          ]),
        );
      },
    );
  }

  Widget _similarArtists() {
    if (_similar.isEmpty) return const _EmptySection(label: 'Похожие исполнители не найдены');
    return SizedBox(
      height: 142,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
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
                  ? const SizedBox(width: 84, height: 84, child: ColoredBox(color: Color(0xFF252830), child: Icon(Icons.person_outline)))
                  : CachedNetworkImage(imageUrl: picture, width: 84, height: 84, fit: BoxFit.cover)),
              const SizedBox(height: 8),
              Text((item['name'] ?? '').toString(), maxLines: 2, textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
            ])),
          );
        },
      ),
    );
  }

  Widget _content() {
    switch (_section) {
      case _ArtistSection.tracks:
        if (_tracks.isEmpty) return const _EmptySection(label: 'Популярные треки не найдены');
        return Column(children: [
          const Align(alignment: Alignment.centerLeft, child: Padding(
            padding: EdgeInsets.only(bottom: 5),
            child: Text('Популярные треки', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          )),
          for (final track in _tracks) _trackRow(track),
        ]);
      case _ArtistSection.albums:
        return _albumGrid();
      case _ArtistSection.similar:
        return _similarArtists();
      case _ArtistSection.about:
        final bio = (_artist['bio'] ?? _artist['description'] ?? '').toString().trim();
        return Text(bio.isEmpty ? 'Информация об исполнителе пока недоступна.' : bio,
            style: const TextStyle(color: Colors.white70, height: 1.55, fontSize: 14));
    }
  }

  @override
  Widget build(BuildContext context) {
    final bannerUrl = (_artist['picture_xl'] ?? _artist['picture_big'] ?? _artist['picture_medium'] ?? '').toString();
    return RefreshIndicator(
      onRefresh: _loadProfile,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 28),
        children: [
          SizedBox(
            height: 224,
            child: Stack(clipBehavior: Clip.none, children: [
              Positioned.fill(child: bannerUrl.isEmpty
                  ? const ColoredBox(color: Color(0xFF24272D))
                  : ColorFiltered(
                      colorFilter: const ColorFilter.matrix(<double>[
                        0.2126, 0.7152, 0.0722, 0, 0,
                        0.2126, 0.7152, 0.0722, 0, 0,
                        0.2126, 0.7152, 0.0722, 0, 0,
                        0, 0, 0, 1, 0,
                      ]),
                      child: CachedNetworkImage(imageUrl: bannerUrl, fit: BoxFit.cover),
                    )),
              Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(
                gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
                  colors: [Colors.black.withValues(alpha: 0.08), Colors.black.withValues(alpha: 0.78)]),
              ))),
              Positioned(left: 20, bottom: -42, child: Container(
                padding: const EdgeInsets.all(3),
                decoration: const BoxDecoration(color: Color(0xFF111318), shape: BoxShape.circle),
                child: ClipOval(child: _picture.isEmpty
                    ? const SizedBox(width: 82, height: 82, child: ColoredBox(color: Color(0xFF252830), child: Icon(Icons.person, size: 36)))
                    : CachedNetworkImage(imageUrl: _picture, width: 82, height: 82, fit: BoxFit.cover)),
              )),
              Positioned(
                left: 12,
                top: 12,
                child: IconButton(
                  tooltip: 'Назад к поиску',
                  onPressed: widget.onBack,
                  style: IconButton.styleFrom(backgroundColor: Colors.black54, foregroundColor: Colors.white),
                  icon: const Icon(Icons.arrow_back_rounded),
                ),
              ),
            ]),
          ),
          const SizedBox(height: 50),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Flexible(child: Text(_name, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800))),
                if (_artist['verified'] == true) ...[
                  const SizedBox(width: 6),
                  const Icon(Icons.verified_rounded, color: Colors.lightBlueAccent, size: 18),
                ],
              ]),
              const SizedBox(height: 4),
              Text(_formatFans(_artist['nb_fan']), style: const TextStyle(color: Colors.white60, fontSize: 12)),
              const SizedBox(height: 16),
              Row(children: [
                Expanded(child: SizedBox(height: 46, child: FilledButton(
                  onPressed: _toggleFollowing,
                  style: FilledButton.styleFrom(
                    backgroundColor: _following ? const Color(0xFF30343B) : Colors.white,
                    foregroundColor: _following ? Colors.white : Colors.black,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                  ),
                  child: Text(_following ? 'Вы подписаны' : 'Подписаться',
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                ))),
                const SizedBox(width: 10),
                SizedBox(width: 48, height: 46, child: OutlinedButton(
                  onPressed: _shareArtist,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white24),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                    padding: EdgeInsets.zero,
                  ),
                  child: const Icon(Icons.share_outlined, size: 19),
                )),
              ]),
            ],
          )),
          const SizedBox(height: 12),
          SingleChildScrollView(scrollDirection: Axis.horizontal, child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(children: [
              _sectionButton('Треки', _ArtistSection.tracks),
              _sectionButton('Альбомы', _ArtistSection.albums),
              _sectionButton('Похожие исполнители', _ArtistSection.similar),
              _sectionButton('Об исполнителе', _ArtistSection.about),
            ]),
          )),
          const Divider(height: 1, color: Colors.white12),
          Padding(padding: const EdgeInsets.fromLTRB(20, 18, 20, 8), child:
            _loading
              ? const Center(child: Padding(padding: EdgeInsets.all(30), child: CircularProgressIndicator()))
              : _error != null
                  ? Column(children: [
                      Text(_error!, style: const TextStyle(color: Colors.white60)),
                      TextButton(onPressed: _loadProfile, child: const Text('Повторить')),
                    ])
                  : _content(),
          ),
        ],
      ),
    );
  }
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
