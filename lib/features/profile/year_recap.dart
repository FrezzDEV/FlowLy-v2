import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/data/metadata/track_metadata.dart';
import 'listening_stats.dart';
import 'profile_screen.dart';

/// The year that has something to tell: the current one, or the latest that
/// was listened in.
({int year, MonthStats stats, String? bestMonth}) yearSummary(
  Map<String, MonthStats> months,
  int currentYear,
) {
  final years = {
    for (final key in months.keys) int.tryParse(key.split('-').first) ?? 0,
  };
  final year = years.contains(currentYear) || years.isEmpty
      ? currentYear
      : years.reduce((a, b) => a > b ? a : b);
  final total = MonthStats();
  String? best;
  for (final entry in months.entries) {
    if (!entry.key.startsWith('$year-')) continue;
    total.merge(entry.value);
    if (best == null || entry.value.seconds > months[best]!.seconds) {
      best = entry.key;
    }
  }
  return (year: year, stats: total, bestMonth: best);
}

/// The listening of a year told as full-screen stories. Open at any time.
class YearRecapScreen extends StatefulWidget {
  const YearRecapScreen({super.key});

  @override
  State<YearRecapScreen> createState() => _YearRecapScreenState();
}

class _YearRecapScreenState extends State<YearRecapScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _timer = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 7),
  )..addStatusListener((status) {
      if (status == AnimationStatus.completed) _step(1);
    });
  int _page = 0;
  int _count = 1;

  static const _colors = [
    [Color(0xFF8E54E9), Color(0xFF1B0F3B)],
    [Color(0xFF1DB954), Color(0xFF06281A)],
    [Color(0xFFFF5E9C), Color(0xFF3A0B24)],
    [Color(0xFFFF8A3D), Color(0xFF3B1504)],
    [Color(0xFF1E88E5), Color(0xFF07213C)],
    [Color(0xFFE5484D), Color(0xFF2E0A0C)],
    [Color(0xFF00BFA6), Color(0xFF04302B)],
  ];

  @override
  void initState() {
    super.initState();
    ListeningStats.instance.load().then((_) {
      if (mounted) setState(() {});
    });
    _timer.forward();
  }

  @override
  void dispose() {
    _timer.dispose();
    super.dispose();
  }

  void _step(int by) {
    final next = (_page + by).clamp(0, _count - 1);
    // The last story stays until it is closed.
    if (next == _page && by > 0) return;
    setState(() => _page = next);
    _timer.forward(from: 0);
  }

  void _openDetails() {
    _timer.stop();
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const ProfileScreen()));
  }

  @override
  Widget build(BuildContext context) {
    final summary = yearSummary(ListeningStats.instance.months, DateTime.now().year);
    final pages = _pages(summary.year, summary.stats, summary.bestMonth);
    _count = pages.length;
    final page = _page.clamp(0, _count - 1);
    return Scaffold(
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (details) => _step(
          details.localPosition.dx < MediaQuery.sizeOf(context).width / 3 ? -1 : 1,
        ),
        onLongPressStart: (_) => _timer.stop(),
        onLongPressEnd: (_) => _timer.forward(),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: _colors[page % _colors.length],
            ),
          ),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
              child: Column(
                children: [
                  Row(
                    children: [
                      for (var i = 0; i < _count; i++)
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 2),
                            child: AnimatedBuilder(
                              animation: _timer,
                              builder: (context, _) => LinearProgressIndicator(
                                value: i < page
                                    ? 1
                                    : i == page
                                        ? _timer.value
                                        : 0,
                                minHeight: 3,
                                color: Colors.white,
                                backgroundColor: Colors.white24,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: IconButton(
                      tooltip: 'Закрыть',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded, color: Colors.white),
                    ),
                  ),
                  Expanded(
                    child: Center(
                      child: SingleChildScrollView(child: pages[page]),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _pages(int year, MonthStats stats, String? bestMonth) {
    final details = TextButton(
      onPressed: _openDetails,
      style: TextButton.styleFrom(foregroundColor: Colors.white),
      child: const Text('Вся статистика'),
    );
    if (stats.seconds == 0) {
      return [
        _story([
          _small('Твои итоги $year'),
          _big('Пока пусто'),
          _small('Включите музыку — и здесь появится ваша история.'),
          details,
        ]),
      ];
    }
    final artists = topOf(stats.artists);
    final tracks = topOf(stats.tracks);
    final genres = topOf(stats.genres);
    final parts = topOf(stats.dayParts, 1);
    final minutes = stats.seconds ~/ 60;
    return [
      _story([
        _big('Твой $year'),
        _small('Посмотрим, что звучало. Нажимай, чтобы листать.'),
      ]),
      _story([
        _small('Ты слушал музыку'),
        _big('$minutes мин'),
        _small(minutes >= 60 ? 'Это ${listenedText(stats.seconds)}' : 'Всё только начинается'),
      ]),
      if (artists.isNotEmpty)
        _story([
          _small('Исполнитель года'),
          _ArtistAvatar(artists.first.key),
          _big(artists.first.key),
          _small(listenedText(artists.first.value)),
        ]),
      if (artists.isNotEmpty) _story([_big('Топ исполнителей'), ..._ranking(artists)]),
      if (tracks.isNotEmpty) _story([_big('Топ треков'), ..._ranking(tracks)]),
      if (genres.isNotEmpty) _story([_big('Твои жанры'), ..._ranking(genres)]),
      _story([
        if (bestMonth != null) ...[
          _small('Самый музыкальный месяц'),
          _big(monthTitle(bestMonth)),
        ],
        if (parts.isNotEmpty)
          _small('Чаще всего слушаешь ${parts.first.key.toLowerCase()}'),
      ]),
      _story([
        _big('Итоги $year'),
        _small('$minutes минут музыки'),
        if (artists.isNotEmpty) _small('Исполнитель: ${artists.first.key}'),
        if (tracks.isNotEmpty) _small('Трек: ${tracks.first.key}'),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: () {
            _timer.stop();
            SharePlus.instance.share(ShareParams(
              text: [
                'Мои итоги $year в FlowLy',
                '$minutes минут музыки',
                if (artists.isNotEmpty) 'Исполнитель года: ${artists.first.key}',
                if (tracks.isNotEmpty) 'Трек года: ${tracks.first.key}',
              ].join('\n'),
            ));
          },
          style: FilledButton.styleFrom(
            backgroundColor: Colors.white,
            foregroundColor: Colors.black,
          ),
          icon: const Icon(Icons.share_rounded),
          label: const Text('Поделиться'),
        ),
        details,
      ]),
    ];
  }

  Widget _story(List<Widget> children) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final child in children)
            Padding(padding: const EdgeInsets.symmetric(vertical: 7), child: child),
        ],
      );

  Widget _big(String text) => Text(
        text,
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 40, height: 1.1, fontWeight: FontWeight.w900, color: Colors.white),
      );

  Widget _small(String text) => Text(
        text,
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 17, height: 1.4, color: Colors.white),
      );

  List<Widget> _ranking(List<MapEntry<String, int>> top) => [
        for (var i = 0; i < top.length; i++)
          Row(children: [
            SizedBox(
              width: 40,
              child: Text('${i + 1}', style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w900, color: Colors.white)),
            ),
            Expanded(
              child: Text(top[i].key, maxLines: 2, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: Colors.white)),
            ),
            const SizedBox(width: 8),
            Text(listenedText(top[i].value), style: const TextStyle(fontSize: 12, color: Colors.white70)),
          ]),
      ];
}

class _ArtistAvatar extends StatefulWidget {
  const _ArtistAvatar(this.name);

  final String name;

  @override
  State<_ArtistAvatar> createState() => _ArtistAvatarState();
}

class _ArtistAvatarState extends State<_ArtistAvatar> {
  late final Future<String?> _picture = TrackMetadataService.instance
      .resolveArtist(ArtistCredit(widget.name))
      .then((artist) => artist.picture);

  @override
  Widget build(BuildContext context) => FutureBuilder<String?>(
        future: _picture,
        builder: (context, snapshot) {
          final url = snapshot.data ?? '';
          return CircleAvatar(
            radius: 90,
            backgroundColor: Colors.white12,
            foregroundImage: url.isEmpty ? null : NetworkImage(url),
            child: const Icon(Icons.person_rounded, size: 80, color: Colors.white70),
          );
        },
      );
}
