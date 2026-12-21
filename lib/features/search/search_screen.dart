import 'dart:async';

import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';

import '../../core/data/deezer/deezer_service.dart';
import '../../core/data/api/flowly_api_service.dart';
import '../player/player_controller.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _controller = TextEditingController();
  final _resultsScrollController = ScrollController();
  Timer? _debounce;
  List<DeezerTrackData> _results = const [];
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
      _hasMore = true;
      setState(() {
        _results = const [];
        _loading = true;
        _loadingMore = false;
        _error = null;
      });
      if (recordHistory) unawaited(_player.recordSearchQuery(query));
      try {
        final results = await DeezerService.instance.searchTracks(
          query,
          limit: _pageSize,
          offset: 0,
        );
        if (!mounted || requestId != _request) return;
        setState(() {
          _results = results;
          _offset = results.length;
          _hasMore = results.length == _pageSize;
          _loading = false;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) => _onResultsScroll());
      } catch (_) {
        if (!mounted || requestId != _request) return;
        setState(() {
          _loading = false;
          _error = 'Не удалось загрузить результаты. Проверь подключение.';
        });
      }
    });
  }

  void _onResultsScroll() {
    if (!_resultsScrollController.hasClients || _loading || _loadingMore || !_hasMore) {
      return;
    }
    final position = _resultsScrollController.position;
    if (position.maxScrollExtent - position.pixels <= 280) {
      unawaited(_loadMore());
    }
  }

  Future<void> _loadMore() async {
    if (_loading || _loadingMore || !_hasMore || _activeQuery.isEmpty) return;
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

  Widget _trackTile(PlayerTrack track, {bool searched = false}) => ListTile(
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
        subtitle: Text(
          [track.artist, if (track.album.isNotEmpty) track.album].join(' · '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Colors.white54),
        ),
        onTap: () async {
          if (searched) unawaited(_player.recordSelectedSearchTrack(track));
          await _player.playTrack(track);
        },
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (track.deezerId != null)
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_horiz_rounded, color: Colors.white54),
                color: const Color(0xFF24262B),
                onSelected: (value) async {
                  if (value != 'report_ai') return;
                  final confirmed = await showDialog<bool>(
                    context: context,
                    builder: (dialogContext) => AlertDialog(
                      backgroundColor: const Color(0xFF202329),
                      title: const Text('Пожаловаться на ИИ-трек'),
                      content: const Text('Отправить команде FlowLy жалобу на возможную ИИ-генерацию этого трека?'),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Отмена')),
                        TextButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Отправить')),
                      ],
                    ),
                  );
                  if (confirmed != true || !mounted) return;
                  try {
                    await FlowLyApiService.instance.reportAiTrack(track.deezerId!);
                    if (mounted) ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Жалоба отправлена')),
                    );
                  } catch (_) {
                    if (mounted) ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Не удалось отправить жалобу')),
                    );
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'report_ai', child: Text('Пожаловаться: ИИ-трек')),
                ],
              ),
            const Icon(Icons.play_arrow_rounded),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _player.searchHistoryRevision,
        builder: (context, _) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: _controller,
                  onChanged: _search,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (value) => _search(value, recordHistory: true),
                  decoration: InputDecoration(
                    hintText: 'Треки, исполнители, альбомы',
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
                if (_bestCompletion != null)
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
                const SizedBox(height: 16),
                if (_controller.text.isEmpty)
                  Expanded(
                    child: ListView(
                      children: [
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
                            _trackTile(track),
                        ],
                        if (_player.recentSearchQueries.isEmpty &&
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
