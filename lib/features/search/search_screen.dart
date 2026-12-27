import 'dart:async';

import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';

import '../../core/data/metadata/track_metadata.dart';
import '../../core/data/deezer/deezer_service.dart';
import '../../core/data/lyrics/lrclib_service.dart';
import '../library/playlist_sheets.dart';
import '../player/player_controller.dart';
import 'track_badges.dart';
import 'artist_profile_screen.dart';

enum _SearchMode { tracks, artists, albums, lyrics }

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => SearchScreenState();
}

class SearchScreenState extends State<SearchScreen> {
  final _controller = TextEditingController();
  final _resultsScrollController = ScrollController();
  Timer? _debounce;
  List<DeezerTrackData> _results = const [];
  List<Map<String, dynamic>> _artistResults = const [];
  List<Map<String, dynamic>> _albumResults = const [];
  Map<String, dynamic>? _openedArtist;
  Map<String, dynamic>? _openedAlbum;
  Map<String, dynamic>? _artistBeforeAlbum;
  _SearchMode _searchMode = _SearchMode.tracks;
  bool _loading = false;
  String? _error;
  int _request = 0;
  static const int _pageSize = 25;
  int _offset = 0;
  bool _hasMore = false;
  bool _loadingMore = false;
  String _activeQuery = '';
  PlayerController get _player => PlayerController.instance;

  @override
  void initState() {
    super.initState();
    _resultsScrollController.addListener(_onResultsScroll);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _resultsScrollController.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _search(String value, {bool recordHistory = false}) {
    _debounce?.cancel();
    final query = value.trim();
    if (query.isEmpty) {
      _request++;
      setState(() {
        _results = const [];
        _artistResults = const [];
        _albumResults = const [];
        _openedArtist = null;
        _openedAlbum = null;
        _activeQuery = '';
        _offset = 0;
        _hasMore = false;
        _loadingMore = false;
        _loading = false;
        _error = null;
      });
      return;
    }
    final requestId = ++_request;
    _debounce = Timer(const Duration(milliseconds: 350), () async {
      _activeQuery = query;
      _offset = 0;
      _hasMore = _searchMode == _SearchMode.tracks;
      setState(() {
        _results = const [];
        _artistResults = const [];
        _albumResults = const [];
        _openedArtist = null;
        _openedAlbum = null;
        _loading = true;
        _loadingMore = false;
        _error = null;
      });
      if (recordHistory) unawaited(_player.recordSearchQuery(query));
      try {
        if (_searchMode == _SearchMode.artists) {
          final results = await DeezerService.instance.searchArtists(query);
          if (!mounted || requestId != _request) return;
          setState(() { _artistResults = results; _loading = false; });
        } else if (_searchMode == _SearchMode.albums) {
          final results = await DeezerService.instance.searchAlbums(query);
          if (!mounted || requestId != _request) return;
          setState(() { _albumResults = results; _loading = false; });
        } else if (_searchMode == _SearchMode.lyrics) {
          // LRCLIB's q searches indexed track/artist/album metadata, not lyric
          // bodies. Also send the phrase to the multi-provider music search,
          // which can resolve lyric fragments through YouTube Music search.
          final responses = await Future.wait<Object>([
            DeezerService.instance
                .searchTracks(query, limit: _pageSize)
                .catchError((_) => <DeezerTrackData>[]),
            LrclibService.instance
                .search(query, limit: 16)
                .catchError((_) => <Map<String, dynamic>>[]),
          ]);
          final catalogTracks = responses[0] as List<DeezerTrackData>;
          final lyricRecords = responses[1] as List<Map<String, dynamic>>;
          final metadataTracks = <DeezerTrackData>[];
          for (final hit in lyricRecords) {
            final title = (hit['trackName'] ?? '').toString().trim();
            final artist = (hit['artistName'] ?? '').toString().trim();
            if (title.isEmpty || artist.isEmpty) continue;
            try {
              metadataTracks.addAll(
                await DeezerService.instance.searchTracks('$artist $title', limit: 2),
              );
            } catch (_) {
              // Keep the phrase-search results even if a metadata fallback fails.
            }
          }
          final unique = <int>{};
          final results = [...catalogTracks, ...metadataTracks]
              .where((track) => unique.add(track.id))
              .take(_pageSize)
              .toList(growable: false);
          if (!mounted || requestId != _request) return;
          setState(() {
            _results = results;
            _offset = results.length;
            _hasMore = false;
            _loading = false;
          });
        } else {
          final results = await DeezerService.instance.searchTracks(
            query, limit: _pageSize, offset: 0,
          );
          if (!mounted || requestId != _request) return;
          setState(() {
            _results = results;
            _offset = results.length;
            _hasMore = results.length == _pageSize;
            _loading = false;
          });
          WidgetsBinding.instance.addPostFrameCallback((_) => _onResultsScroll());
        }
      } catch (_) {
        if (!mounted || requestId != _request) return;
        setState(() {
          _loading = false;
          _error = 'Не удалось загрузить результаты. Проверь подключение.';
        });
      }
    });
  }

  void openArtistFromPlayer(PlayerTrack track, ArtistCredit credit) {
    final picture = credit.picture ?? track.artistImageUrl ?? track.imageUrl;
    _openArtist(<String, dynamic>{
      'name': credit.name,
      'id': credit.id,
      'picture': picture,
      'picture_medium': picture,
      'picture_big': picture,
    });
  }

  void _openArtist(Map<String, dynamic> artist) {
    _debounce?.cancel();
    unawaited(_player.recordSearchedArtist(artist));
    _request++;
    setState(() {
      _artistBeforeAlbum = null;
      _openedArtist = Map<String, dynamic>.from(artist);
      _openedAlbum = null;
      _activeQuery = '';
      _loading = false;
      _loadingMore = false;
      _error = null;
      _hasMore = false;
      _searchMode = _SearchMode.tracks;
      _results = const [];
    });
  }

  Future<void> _openAlbum(Map<String, dynamic> album) async {
    _debounce?.cancel();
    final id = album['id'];
    if (id is! num) return;
    final requestId = ++_request;
    setState(() {
      _artistBeforeAlbum = _openedArtist;
      _openedAlbum = album;
      _openedArtist = null;
      _activeQuery = '';
      _loading = true;
      _error = null;
      _hasMore = false;
      _searchMode = _SearchMode.tracks;
      _results = const [];
    });
    try {
      final tracks = await DeezerService.instance
          .fetchAlbumTracks(id.toInt(), albumFallback: album)
          .timeout(const Duration(seconds: 16));
      if (!mounted || requestId != _request) return;
      setState(() { _results = tracks; _loading = false; });
    } catch (_) {
      if (!mounted || requestId != _request) return;
      setState(() {
        _loading = false;
        _error = 'Не удалось загрузить альбом. Проверь подключение и повтори попытку.';
      });
    }
  }

  void _closeArtistProfile() {
    setState(() {
      _openedArtist = null;
      _searchMode = _SearchMode.artists;
    });
    if (_controller.text.trim().isNotEmpty) _search(_controller.text);
  }

  /// Returns the Search tab to its saved listening/search history.
  void showHistory() {
    _debounce?.cancel();
    _request++;
    _controller.clear();
    setState(() {
      _openedArtist = null;
      _openedAlbum = null;
      _artistBeforeAlbum = null;
      _searchMode = _SearchMode.tracks;
      _results = const [];
      _artistResults = const [];
      _albumResults = const [];
      _activeQuery = '';
      _offset = 0;
      _hasMore = false;
      _loadingMore = false;
      _loading = false;
      _error = null;
    });
  }

  bool handleSystemBack() {
    if (_openedArtist != null || _openedAlbum != null || _controller.text.isNotEmpty) {
      showHistory();
      return true;
    }
    return false;
  }

  void _closeAlbum() {
    final artist = _artistBeforeAlbum;
    if (artist != null) {
      setState(() {
        _openedAlbum = null;
        _openedArtist = artist;
        _artistBeforeAlbum = null;
        _results = const [];
        _loading = false;
        _error = null;
      });
      return;
    }
    setState(() {
      _openedAlbum = null;
      _results = const [];
      _loading = false;
      _error = null;
    });
    if (_controller.text.trim().isNotEmpty) _search(_controller.text);
  }

  void _selectSearchMode(_SearchMode mode) {
    if (_searchMode == mode) return;
    setState(() => _searchMode = mode);
    if (_controller.text.trim().isNotEmpty) _search(_controller.text);
  }

  void _onResultsScroll() {
    if (_searchMode != _SearchMode.tracks || !_resultsScrollController.hasClients || _loading || _loadingMore || !_hasMore) {
      return;
    }
    final position = _resultsScrollController.position;
    if (position.maxScrollExtent - position.pixels <= 280) {
      unawaited(_loadMore());
    }
  }

  Future<void> _loadMore() async {
    if (_searchMode != _SearchMode.tracks || _loading || _loadingMore || !_hasMore || _activeQuery.isEmpty) return;
    final query = _activeQuery;
    final requestId = _request;
    final offset = _offset;
    setState(() => _loadingMore = true);
    try {
      final page = await DeezerService.instance.searchTracks(
        query,
        limit: _pageSize,
        offset: offset,
      );
      if (!mounted || requestId != _request) return;
      final knownIds = _results.map((item) => item.id).toSet();
      final additions = page.where((item) => knownIds.add(item.id)).toList();
      setState(() {
        _results = [..._results, ...additions];
        _offset = offset + page.length;
        _hasMore = page.length == _pageSize;
        _loadingMore = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => _onResultsScroll());
    } catch (_) {
      if (!mounted || requestId != _request) return;
      setState(() => _loadingMore = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Не удалось загрузить следующую страницу поиска.')),
      );
    }
  }

  String? get _bestCompletion {
    final query = _controller.text.trim().toLowerCase();
    if (query.length < 3) return null;
    final candidates = <String>{};
    for (final track in _results) {
      for (final candidate in [track.artist, track.title]) {
        final clean = candidate.trim();
        final normalized = clean.toLowerCase();
        if (normalized.startsWith(query) && normalized.length > query.length) {
          candidates.add(clean);
        }
      }
    }
    if (candidates.isEmpty) return null;
    // Prefer an artist completion (e.g. "mor" -> "Morgenshtern").
    for (final track in _results) {
      final artist = track.artist.trim();
      if (artist.toLowerCase().startsWith(query) &&
          artist.length > query.length) {
        return artist;
      }
    }
    return candidates.first;
  }

  void _applyCompletion(String completion) {
    setState(() {
      _controller.value = TextEditingValue(
        text: completion,
        selection: TextSelection.collapsed(offset: completion.length),
      );
    });
    _search(completion);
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

  Widget _trackTile(
    PlayerTrack track, {
    bool searched = false,
    bool removeFromHistory = false,
  }) {
    final tile = ListTile(
      contentPadding: EdgeInsets.zero,
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(9),
        child: track.imageUrl == null
            ? const SizedBox(
                width: 50,
                height: 50,
                child: ColoredBox(
                  color: Color(0xFF252830),
                  child: Icon(Icons.music_note_rounded),
                ),
              )
            : CachedNetworkImage(
                imageUrl: track.imageUrl!,
                width: 50,
                height: 50,
                memCacheWidth: 150,
                fit: BoxFit.cover,
                placeholder: (_, __) => const SizedBox(
                  width: 50,
                  height: 50,
                  child: ColoredBox(
                    color: Color(0xFF252830),
                    child: Icon(Icons.music_note_rounded),
                  ),
                ),
                errorWidget: (_, __, ___) => const SizedBox(
                  width: 50,
                  height: 50,
                  child: ColoredBox(
                    color: Color(0xFF252830),
                    child: Icon(Icons.music_note_rounded),
                  ),
                ),
              ),
      ),
      title: Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: BadgedSubtitle(
        track: track,
        text: [track.artist, if (track.album.isNotEmpty) track.album].join(' · '),
        style: const TextStyle(color: Colors.white54),
      ),
      onTap: () async {
        if (searched) unawaited(_player.recordSelectedSearchTrack(track));
        await _player.playTrack(track);
      },
      onLongPress: () => showSaveTrackToPlaylistSheet(context, track),
      trailing: const Icon(Icons.play_arrow_rounded),
    );
    if (!searched && !removeFromHistory) return tile;

    final key = track.deezerId?.toString() ?? '${track.title}|${track.artist}';
    return Dismissible(
      key: ValueKey('search-result:$key'),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 22),
        color: Colors.red.withValues(alpha: .18),
        child: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent),
      ),
      onDismissed: (_) {
        if (removeFromHistory) {
          unawaited(_player.removeSelectedSearchTrack(track));
        } else {
          setState(() {
            _results.removeWhere((item) =>
                item.id == track.deezerId ||
                (item.title == track.title && item.artist == track.artist));
          });
        }
      },
      child: tile,
    );
  }

  Widget _modeChip(String label, _SearchMode mode) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
          label: Text(label),
          selected: _searchMode == mode,
          onSelected: (_) => _selectSearchMode(mode),
          selectedColor: Colors.white,
          backgroundColor: const Color(0xFF202329),
          labelStyle: TextStyle(
            color: _searchMode == mode ? Colors.black : Colors.white70,
            fontWeight: FontWeight.w600,
          ),
          side: BorderSide.none,
          showCheckmark: false,
        ),
      );

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _player.searchHistoryRevision,
        // The artist profile runs to the edges of the screen, so it is not
        // wrapped in the margins of the search page.
        builder: (context, _) => _openedArtist != null
            ? ArtistProfileScreen(
                key: ValueKey(_openedArtist!['id']),
                artist: _openedArtist!,
                onOpenArtist: _openArtist,
                onOpenAlbum: _openAlbum,
                onBack: _closeArtistProfile,
              )
            : SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_openedArtist == null && _openedAlbum == null)
                  TextField(
                  controller: _controller,
                  onChanged: _search,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (value) => _search(value, recordHistory: true),
                  decoration: InputDecoration(
                    hintText: switch (_searchMode) {
                      _SearchMode.tracks => 'Название трека',
                      _SearchMode.artists => 'Имя исполнителя',
                      _SearchMode.albums => 'Название альбома',
                      _SearchMode.lyrics => 'Строка из песни',
                    },
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: IconButton(
                      onPressed: () {
                        _controller.clear();
                        _search('');
                      },
                      icon: const Icon(Icons.close_rounded),
                    ),
                    filled: true,
                    fillColor: const Color(0xFF191B1F),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                if (_openedArtist == null && _openedAlbum == null) const SizedBox(height: 10),
                if (_openedArtist == null && _openedAlbum == null)
                  SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _modeChip('Треки', _SearchMode.tracks),
                      _modeChip('Исполнители', _SearchMode.artists),
                      _modeChip('Альбомы', _SearchMode.albums),
                      _modeChip('По тексту', _SearchMode.lyrics),
                    ],
                  ),
                ),
                if (_openedArtist == null && _openedAlbum == null && _bestCompletion != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Material(
                      color: const Color(0xFF202329),
                      borderRadius: BorderRadius.circular(12),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => _applyCompletion(_bestCompletion!),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 11,
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.auto_awesome_rounded,
                                size: 18,
                                color: Colors.white60,
                              ),
                              const SizedBox(width: 10),
                              const Text(
                                'Возможно, вы ищете:',
                                style: TextStyle(
                                  color: Colors.white54,
                                  fontSize: 12,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  _bestCompletion!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const Icon(
                                Icons.north_west_rounded,
                                size: 16,
                                color: Colors.white38,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                if (_openedArtist == null && _openedAlbum == null) const SizedBox(height: 16),
                if (_openedAlbum != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Row(
                      children: [
                        if (_openedAlbum != null)
                          IconButton(
                            tooltip: 'Назад',
                            onPressed: _closeAlbum,
                            icon: const Icon(Icons.arrow_back_rounded),
                          ),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(_openedArtist != null ? 40 : 10),
                          child: _openedArtist != null
                              ? CachedNetworkImage(
                                  imageUrl: (_openedArtist!['picture_big'] ??
                                          _openedArtist!['picture_medium'] ??
                                          _openedArtist!['picture'] ?? '')
                                      .toString(),
                                  width: 76,
                                  height: 76,
                                  fit: BoxFit.cover,
                                  placeholder: (_, __) => const SizedBox(
                                    width: 76, height: 76,
                                    child: ColoredBox(color: Color(0xFF252830), child: Icon(Icons.person_outline, size: 30)),
                                  ),
                                  errorWidget: (_, __, ___) => const SizedBox(
                                    width: 76, height: 76,
                                    child: ColoredBox(color: Color(0xFF252830), child: Icon(Icons.person_outline, size: 30)),
                                  ),
                                )
                              : CachedNetworkImage(
                                  imageUrl: (_openedAlbum!['cover_xl'] ??
                                          _openedAlbum!['cover_big'] ??
                                          _openedAlbum!['cover_medium'] ??
                                          _openedAlbum!['cover'] ?? '')
                                      .toString(),
                                  width: 76,
                                  height: 76,
                                  fit: BoxFit.cover,
                                  placeholder: (_, __) => const SizedBox(
                                    width: 76, height: 76,
                                    child: ColoredBox(color: Color(0xFF252830), child: Icon(Icons.album_outlined, size: 30)),
                                  ),
                                  errorWidget: (_, __, ___) => const SizedBox(
                                    width: 76, height: 76,
                                    child: ColoredBox(color: Color(0xFF252830), child: Icon(Icons.album_outlined, size: 30)),
                                  ),
                                ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _openedArtist != null ? 'Исполнитель' : 'Альбом',
                                style: const TextStyle(color: Colors.white54, fontSize: 12),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                (_openedArtist?['name'] ?? _openedAlbum?['title'] ?? '').toString(),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                              ),
                              if (_openedAlbum != null)
                                Text(
                                  (_openedAlbum!['artist'] is Map
                                      ? (_openedAlbum!['artist']['name'] ?? '')
                                      : '').toString(),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Colors.white60),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                if (_openedArtist == null &&
                    _openedAlbum == null &&
                    _controller.text.isEmpty)
                  Expanded(
                    child: ListView(
                      children: [
                        if (_player.recentSearchedArtists.isNotEmpty) ...[
                          const Text(
                            'Недавно открытые исполнители',
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 6),
                          for (final artist in _player.recentSearchedArtists)
                            Dismissible(
                              key: ValueKey('searched-artist:${artist['id'] ?? artist['name']}'),
                              direction: DismissDirection.endToStart,
                              background: Container(
                                alignment: Alignment.centerRight,
                                padding: const EdgeInsets.only(right: 22),
                                color: Colors.red.withValues(alpha: .18),
                                child: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent),
                              ),
                              onDismissed: (_) => unawaited(_player.removeSearchedArtist(artist)),
                              child: ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: ClipOval(
                                  child: (artist['picture'] ?? '').toString().isEmpty
                                      ? const SizedBox(
                                          width: 48,
                                          height: 48,
                                          child: ColoredBox(
                                            color: Color(0xFF252830),
                                            child: Icon(Icons.person_outline_rounded, color: Colors.white70),
                                          ),
                                        )
                                      : CachedNetworkImage(
                                          imageUrl: artist['picture'].toString(),
                                          width: 48,
                                          height: 48,
                                          fit: BoxFit.cover,
                                          placeholder: (_, __) => const SizedBox(
                                            width: 48,
                                            height: 48,
                                            child: ColoredBox(color: Color(0xFF252830)),
                                          ),
                                          errorWidget: (_, __, ___) => const SizedBox(
                                            width: 48,
                                            height: 48,
                                            child: ColoredBox(
                                              color: Color(0xFF252830),
                                              child: Icon(Icons.person_outline_rounded, color: Colors.white70),
                                            ),
                                          ),
                                        ),
                                ),
                                title: Text((artist['name'] ?? '').toString()),
                                subtitle: const Text('Исполнитель', style: TextStyle(color: Colors.white54)),
                                trailing: const Icon(Icons.north_west_rounded, color: Colors.white38, size: 18),
                                onTap: () => _openArtist(artist),
                              ),
                            ),
                          const SizedBox(height: 12),
                        ],
                        if (_player.recentSearchQueries.isNotEmpty) ...[
                          Row(
                            children: [
                              const Expanded(
                                child: Text(
                                  'Недавние запросы',
                                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                                ),
                              ),
                              TextButton(
                                onPressed: _player.clearSearchQueries,
                                child: const Text('Очистить', style: TextStyle(color: Colors.white54)),
                              ),
                            ],
                          ),
                          for (final query in _player.recentSearchQueries)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(Icons.history_rounded, color: Colors.white54),
                              title: Text(query, maxLines: 1, overflow: TextOverflow.ellipsis),
                              trailing: const Icon(Icons.north_west_rounded, color: Colors.white38, size: 18),
                              onTap: () {
                                _controller.text = query;
                                _controller.selection = TextSelection.collapsed(offset: query.length);
                                _search(query, recordHistory: true);
                              },
                            ),
                        ],
                        if (_player.recentSearchTracks.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          const Text('Выбранные из поиска', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                          const SizedBox(height: 8),
                          for (final track in _player.recentSearchTracks)
                            _trackTile(track, removeFromHistory: true),
                        ],
                        if (_player.recentSearchQueries.isEmpty &&
                            _player.recentSearchedArtists.isEmpty &&
                            _player.recentSearchTracks.isEmpty)
                          const Padding(
                            padding: EdgeInsets.only(top: 80),
                            child: Center(
                              child: Text(
                                'Введи название трека или исполнителя',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: Colors.white54),
                              ),
                            ),
                          ),
                      ],
                    ),
                  )
                else if (_loading)
                  const Expanded(child: Center(child: CircularProgressIndicator()))
                else if (_error != null)
                  Expanded(
                    child: Center(
                      child: Text(_error!, textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white60)),
                    ),
                  )
                else if (_searchMode == _SearchMode.artists && _artistResults.isNotEmpty)
                  Expanded(
                    child: ListView.builder(
                      itemCount: _artistResults.length,
                      itemBuilder: (context, index) {
                        final item = _artistResults[index];
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: ClipOval(
                            child: (item['picture_medium'] ?? item['picture_big'] ?? item['picture']) is String &&
                                    (item['picture_medium'] ?? item['picture_big'] ?? item['picture']).toString().isNotEmpty
                                ? CachedNetworkImage(
                                    imageUrl: (item['picture_medium'] ?? item['picture_big'] ?? item['picture']).toString(),
                                    width: 52,
                                    height: 52,
                                    fit: BoxFit.cover,
                                    placeholder: (_, __) => const SizedBox(
                                      width: 52, height: 52,
                                      child: ColoredBox(color: Color(0xFF252830), child: Icon(Icons.person_outline)),
                                    ),
                                    errorWidget: (_, __, ___) => const SizedBox(
                                      width: 52, height: 52,
                                      child: ColoredBox(color: Color(0xFF252830), child: Icon(Icons.person_outline)),
                                    ),
                                  )
                                : const SizedBox(
                                    width: 52, height: 52,
                                    child: ColoredBox(color: Color(0xFF252830), child: Icon(Icons.person_outline)),
                                  ),
                          ),
                          title: Text((item['name'] ?? '').toString()),
                          subtitle: const Text('Исполнитель', style: TextStyle(color: Colors.white54)),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () => _openArtist(item),
                        );
                      },
                    ),
                  )
                else if (_searchMode == _SearchMode.albums && _albumResults.isNotEmpty)
                  Expanded(
                    child: ListView.builder(
                      itemCount: _albumResults.length,
                      itemBuilder: (context, index) {
                        final item = _albumResults[index];
                        final artist = item['artist'] is Map ? (item['artist']['name'] ?? '').toString() : '';
                        final cover = (item['cover_xl'] ?? item['cover_big'] ?? item['cover_medium'] ?? item['cover'] ?? '').toString();
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: cover.isEmpty
                              ? const SizedBox(width: 50, height: 50, child: ColoredBox(color: Color(0xFF252830), child: Icon(Icons.album_outlined)))
                              : ClipRRect(
                                  borderRadius: BorderRadius.circular(8),
                                  child: CachedNetworkImage(
                                    imageUrl: cover,
                                    width: 50,
                                    height: 50,
                                    fit: BoxFit.cover,
                                    placeholder: (_, __) => const SizedBox(
                                      width: 50,
                                      height: 50,
                                      child: ColoredBox(
                                        color: Color(0xFF252830),
                                        child: Icon(Icons.album_outlined),
                                      ),
                                    ),
                                    errorWidget: (_, __, ___) => const SizedBox(
                                      width: 50,
                                      height: 50,
                                      child: ColoredBox(
                                        color: Color(0xFF252830),
                                        child: Icon(Icons.album_outlined),
                                      ),
                                    ),
                                  ),
                                ),
                          title: Text((item['title'] ?? '').toString()),
                          subtitle: Text(artist, style: const TextStyle(color: Colors.white54)),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () => _openAlbum(item),
                        );
                      },
                    ),
                  )
                else if (_results.isEmpty)
                  const Expanded(
                    child: Center(
                      child: Text('Ничего не найдено', style: TextStyle(color: Colors.white60)),
                    ),
                  )
                else
                  Expanded(
                    child: ListView.separated(
                      controller: _resultsScrollController,
                      itemCount: _results.length + (_loadingMore ? 1 : 0),
                      separatorBuilder: (_, __) => const Divider(height: 1, color: Colors.white10),
                      itemBuilder: (context, index) {
                        if (index >= _results.length) {
                          return const Padding(
                            padding: EdgeInsets.symmetric(vertical: 18),
                            child: Center(child: CircularProgressIndicator()),
                          );
                        }
                        return _trackTile(
                          _toPlayerTrack(_results[index]),
                          searched: true,
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
}
