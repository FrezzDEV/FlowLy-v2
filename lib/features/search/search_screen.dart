import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/data/deezer/deezer_service.dart';
import '../player/player_controller.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _controller = TextEditingController();
  Timer? _debounce;
  List<DeezerTrackData> _results = const [];
  bool _loading = false;
  String? _error;
  int _request = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _search(String value) {
    _debounce?.cancel();
    final query = value.trim();
    if (query.isEmpty) {
      setState(() {
        _results = const [];
        _loading = false;
        _error = null;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 350), () async {
      final requestId = ++_request;
      setState(() {
        _loading = true;
        _error = null;
      });
      try {
        final results = await DeezerService.instance.searchTracks(query);
        if (!mounted || requestId != _request) return;
        setState(() {
          _results = results;
          _loading = false;
        });
      } catch (_) {
        if (!mounted || requestId != _request) return;
        setState(() {
          _loading = false;
          _error = 'Не удалось получить результаты Deezer. Попробуй ещё раз.';
        });
      }
    });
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
        previewUrl: item.previewUrl,
        deezerLink: item.link,
      );

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _controller,
                onChanged: _search,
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
              const SizedBox(height: 18),
              if (_controller.text.isEmpty)
                const Expanded(
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.search_rounded, size: 48, color: Colors.white30),
                        SizedBox(height: 12),
                        Text('Найди музыку', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                        SizedBox(height: 6),
                        Text('Поиск по каталогу Deezer', textAlign: TextAlign.center, style: TextStyle(color: Colors.white54)),
                      ],
                    ),
                  ),
                )
              else if (_loading)
                const Expanded(child: Center(child: CircularProgressIndicator()))
              else if (_error != null)
                Expanded(child: Center(child: Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white60))))
              else if (_results.isEmpty)
                const Expanded(child: Center(child: Text('Ничего не найдено', style: TextStyle(color: Colors.white60))))
              else
                Expanded(
                  child: ListView.separated(
                    itemCount: _results.length,
                    separatorBuilder: (_, __) => const Divider(height: 1, color: Colors.white10),
                    itemBuilder: (context, index) {
                      final item = _results[index];
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: ClipRRect(
                          borderRadius: BorderRadius.circular(9),
                          child: item.albumCoverUrl.isEmpty
                              ? const SizedBox(width: 50, height: 50, child: ColoredBox(color: Color(0xFF252830), child: Icon(Icons.music_note_rounded)))
                              : Image.network(item.albumCoverUrl, width: 50, height: 50, fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => const SizedBox(width: 50, height: 50, child: ColoredBox(color: Color(0xFF252830), child: Icon(Icons.music_note_rounded)))),
                        ),
                        title: Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text('${item.artist} · ${item.album}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white54)),
                        onTap: () => PlayerController.instance.playTrack(_toPlayerTrack(item)),
                        trailing: const Icon(Icons.play_arrow_rounded),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      );
}
