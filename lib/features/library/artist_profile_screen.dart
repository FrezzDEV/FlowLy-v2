import 'package:flutter/material.dart';

import '../../core/data/deezer/deezer_service.dart';
import '../../navigation/reveal_stagger.dart';
import '../player/draggable_player.dart';
import '../player/player_controller.dart';
import 'catalog_collection_screen.dart';

class ArtistProfileScreen extends StatefulWidget {
  const ArtistProfileScreen({super.key, required this.artistId, required this.fallbackTrack});
  final int artistId;
  final PlayerTrack fallbackTrack;

  @override
  State<ArtistProfileScreen> createState() => _ArtistProfileScreenState();
}

class _ArtistProfileScreenState extends State<ArtistProfileScreen> {
  late Future<void> _load;
  Map<String, dynamic>? _artist;
  List<Map<String, dynamic>> _albums = const [];
  List<PlayerTrack> _topTracks = const [];
  final Set<int> _busyAlbums = <int>{};
  final PlayerController _player = PlayerController.instance;

  @override
  void initState() {
    super.initState();
    _load = _loadArtist();
  }

  Future<void> _loadArtist() async {
    final results = await Future.wait([
      DeezerService.instance.fetchArtistDetails(widget.artistId),
      DeezerService.instance.fetchArtistAlbums(widget.artistId),
      DeezerService.instance.fetchArtistTracks(widget.artistId, limit: 50),
    ]);
    if (!mounted) return;
    setState(() {
      _artist = results[0] as Map<String, dynamic>;
      _albums = results[1] as List<Map<String, dynamic>>;
      _topTracks = (results[2] as List<DeezerTrackData>).map(_toPlayerTrack).toList();
    });
  }

  PlayerTrack _toPlayerTrack(DeezerTrackData item) => PlayerTrack(
    title: item.title,
    artist: item.artist.isEmpty ? widget.fallbackTrack.artist : item.artist,
    album: item.album,
    color: widget.fallbackTrack.color,
    icon: Icons.music_note_rounded,
    duration: Duration(seconds: item.durationSeconds),
    imageUrl: item.albumCoverUrl.isEmpty ? null : item.albumCoverUrl,
    deezerId: item.id,
    previewUrl: item.previewUrl.isEmpty ? null : item.previewUrl,
    deezerLink: item.link,
    artistImageUrl: item.artistImageUrl.isEmpty ? null : item.artistImageUrl,
    deezerArtistId: item.artistId ?? widget.artistId,
    deezerAlbumId: item.albumId,
    albumTrackCount: item.albumTrackCount,
  );

  int _albumId(Map<String, dynamic> album) => (album['id'] as num?)?.toInt() ?? 0;
  String _albumTitle(Map<String, dynamic> album) => (album['title'] ?? 'Альбом').toString();
  String _albumCover(Map<String, dynamic> album) => (album['cover_xl'] ?? album['cover_big'] ?? album['cover_medium'] ?? '').toString();
  String _albumRelease(Map<String, dynamic> album) => (album['release_date'] ?? '').toString();
  int _albumTrackCount(Map<String, dynamic> album) => (album['nb_tracks'] as num?)?.toInt() ?? 0;

  Future<List<PlayerTrack>> _albumTracks(Map<String, dynamic> album) async =>
      (await DeezerService.instance.fetchAlbumTracks(
        _albumId(album), albumFallback: album,
      )).map(_toPlayerTrack).toList();

  Future<void> _toggleBookmark(Map<String, dynamic> album) async {
    final albumId = _albumId(album);
    final title = _albumTitle(album);
    if (albumId <= 0 || _busyAlbums.contains(albumId)) return;
    setState(() => _busyAlbums.add(albumId));
    try {
      final saved = _player.isAlbumSaved(albumId)
          ? await _player.toggleSavedAlbum(albumId: albumId, title: title, tracks: const [])
          : await _player.toggleSavedAlbum(albumId: albumId, title: title, tracks: await _albumTracks(album));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(saved ? 'Альбом сохранён в библиотеке' : 'Альбом удалён из библиотеки'),
      ));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Не удалось загрузить альбом. Проверь подключение.')),
        );
      }
    } finally {
      if (mounted) setState(() => _busyAlbums.remove(albumId));
    }
  }

  Future<void> _openAlbum(Map<String, dynamic> album) async {
    try {
      final tracks = await _albumTracks(album);
      if (!mounted) return;
      Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => CatalogCollectionScreen(
          title: _albumTitle(album),
          tracks: tracks,
          imageUrl: _albumCover(album),
          trackCount: _albumTrackCount(album),
          albumId: _albumId(album),
        ),
      ));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Не удалось загрузить треки альбома.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _player,
    builder: (context, _) => Scaffold(
      backgroundColor: const Color(0xFF08090B),
      appBar: AppBar(
        backgroundColor: const Color(0xFF08090B),
        surfaceTintColor: Colors.transparent,
        title: const Text('Исполнитель'),
      ),
      body: FutureBuilder<void>(
        future: _load,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError || _artist == null) {
            return Center(
              child: TextButton(onPressed: () => setState(() => _load = _loadArtist()), child: const Text('Повторить загрузку')),
            );
          }
          final artist = _artist!;
          final artistName = (artist['name'] ?? widget.fallbackTrack.artist).toString();
          final artistPicture = (artist['picture_xl'] ?? artist['picture_big'] ?? artist['picture_medium'] ?? widget.fallbackTrack.artistImageUrl ?? '').toString();
          final fans = (artist['nb_fan'] ?? artist['fans'] ?? 0).toString();
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: [
              if (artistPicture.isNotEmpty)
                Center(
                  child: ClipOval(
                    child: Image.network(artistPicture, width: 156, height: 156, fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const SizedBox(width: 156, height: 156, child: Icon(Icons.person, size: 80))),
                  ),
                )
              else
                const Center(child: CircleAvatar(radius: 78, child: Icon(Icons.person, size: 76))),
              const SizedBox(height: 18),
              Text(artistName, textAlign: TextAlign.center, style: const TextStyle(fontSize: 27, fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              Text('$fans слушателей · ${_albums.length} альбомов',
                textAlign: TextAlign.center, style: const TextStyle(color: Colors.white54)),
              const SizedBox(height: 28),
              const Text('Популярные треки', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              for (var i = 0; i < _topTracks.length; i++)
                RevealStagger(
                  index: i,
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Text('${i + 1}', style: const TextStyle(color: Colors.white54)),
                    title: Text(_topTracks[i].title, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(_topTracks[i].album, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white54)),
                    trailing: IconButton(icon: const Icon(Icons.play_arrow_rounded), onPressed: () => _player.playTrack(_topTracks[i])),
                    onTap: () {
                      _player.playTrack(_topTracks[i]);
                      draggablePlayerKey.currentState?.open();
                    },
                  ),
                ),
              const SizedBox(height: 24),
              const Text('Альбомы', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              for (final album in _albums)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: _albumCover(album).isEmpty
                      ? const SizedBox(width: 54, height: 54, child: Icon(Icons.album_rounded))
                      : Image.network(_albumCover(album), width: 54, height: 54, fit: BoxFit.cover),
                  ),
                  title: Text(_albumTitle(album), maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text('${_albumRelease(album).isEmpty ? '' : '${_albumRelease(album)} · '}${_albumTrackCount(album)} треков',
                    style: const TextStyle(color: Colors.white54)),
                  trailing: IconButton(
                    tooltip: _player.isAlbumSaved(_albumId(album)) ? 'Убрать из библиотеки' : 'Сохранить альбом',
                    onPressed: _busyAlbums.contains(_albumId(album)) ? null : () => _toggleBookmark(album),
                    icon: _busyAlbums.contains(_albumId(album))
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                      : Icon(_player.isAlbumSaved(_albumId(album)) ? Icons.bookmark_rounded : Icons.bookmark_border_rounded),
                  ),
                  onTap: () => _openAlbum(album),
                ),
            ],
          );
        },
      ),
    ),
  );
}
