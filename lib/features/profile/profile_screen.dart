import '../../core/theme/flowly_ui.dart';
import 'package:flutter/material.dart';

import '../../core/theme/flowly_accent.dart';
import '../player/player_controller.dart';
import 'listening_stats.dart';

const _months = [
  'Январь', 'Февраль', 'Март', 'Апрель', 'Май', 'Июнь', //
  'Июль', 'Август', 'Сентябрь', 'Октябрь', 'Ноябрь', 'Декабрь',
];

String listenedText(int seconds) {
  final minutes = seconds ~/ 60;
  if (minutes < 60) return '$minutes мин';
  return '${minutes ~/ 60} ч ${minutes % 60} мин';
}

String monthTitle(String key) {
  final parts = key.split('-');
  final month = parts.length == 2 ? int.tryParse(parts[1]) ?? 0 : 0;
  if (month < 1 || month > 12) return key;
  return '${_months[month - 1]} ${parts[0]}';
}

/// The listener's musical profile, built from what was played on this phone.
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final stats = ListeningStats.instance;
    return Scaffold(
      backgroundColor: FlowLyUi.background,
      appBar: AppBar(
        title: const Text('Музыкальный профиль'),
        backgroundColor: FlowLyUi.background,
        surfaceTintColor: Colors.transparent,
      ),
      body: FutureBuilder<void>(
        future: stats.load(),
        builder: (context, _) => ListenableBuilder(
          listenable: stats,
          builder: (context, _) => _content(stats),
        ),
      ),
    );
  }

  Widget _content(ListeningStats stats) {
    final total = stats.total;
    final player = PlayerController.instance;
    final history = stats.months.keys.toList()..sort((a, b) => b.compareTo(a));
    final parts = topOf(total.dayParts, 1);
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      children: [
        const Text('Время прослушивания',
            style: TextStyle(color: Colors.white60)),
        Text(
          listenedText(total.seconds),
          style: TextStyle(
            fontSize: 34,
            fontWeight: FontWeight.w800,
            color: FlowLyAccent.color,
          ),
        ),
        if (total.seconds == 0)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              'Статистика считается с этого обновления. Включите музыку, и она '
              'появится здесь.',
              style: TextStyle(color: Colors.white60, height: 1.4),
            ),
          ),
        ..._ranking('Любимые жанры', total.genres),
        ..._ranking('Топ исполнителей', total.artists),
        ..._ranking('Топ треков', total.tracks),
        const _Title('Предпочтения'),
        if (parts.isNotEmpty)
          _line('Чаще всего слушаете', parts.first.key.toLowerCase()),
        if (player.favoriteArtists.isNotEmpty)
          _line('Подписки', player.favoriteArtists.join(', ')),
        _line(
          'В избранном',
          '${player.playlistById(PlayerController.favoritesPlaylistId)?.tracks.length ?? 0} треков',
        ),
        if (history.isNotEmpty) const _Title('История по месяцам'),
        for (final key in history)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(monthTitle(key)),
            subtitle: Text(
              [
                ...topOf(stats.months[key]!.artists, 1).map((e) => e.key),
                ...topOf(stats.months[key]!.genres, 1).map((e) => e.key),
              ].join(' · '),
              style: const TextStyle(color: Colors.white54),
            ),
            trailing: Text(listenedText(stats.months[key]!.seconds),
                style: const TextStyle(color: Colors.white70)),
          ),
      ],
    );
  }

  List<Widget> _ranking(String title, Map<String, int> counts) {
    final top = topOf(counts);
    if (top.isEmpty) return const [];
    return [
      _Title(title),
      for (var i = 0; i < top.length; i++)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              SizedBox(
                width: 24,
                child: Text('${i + 1}',
                    style: const TextStyle(color: Colors.white54)),
              ),
              Expanded(
                child: Text(top[i].key,
                    maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
              Text(listenedText(top[i].value),
                  style: const TextStyle(color: Colors.white54, fontSize: 12)),
            ],
          ),
        ),
    ];
  }

  Widget _line(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Text.rich(TextSpan(children: [
          TextSpan(
              text: '$label: ',
              style: const TextStyle(color: Colors.white54)),
          TextSpan(text: value),
        ])),
      );
}

class _Title extends StatelessWidget {
  const _Title(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 24, bottom: 8),
        child: Text(text,
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
      );
}
