import '../../core/theme/flowly_ui.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/theme/flowly_accent.dart';
import '../../core/ui/flowly_sheet.dart';
import '../player/player_controller.dart';
import 'room_service.dart';

/// Listening together: create or join a room, invite, see the shared queue.
class RoomScreen extends StatefulWidget {
  const RoomScreen({super.key});

  @override
  State<RoomScreen> createState() => _RoomScreenState();
}

class _RoomScreenState extends State<RoomScreen> {
  final _name = TextEditingController();
  final _code = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    RoomService.instance.savedName().then((name) {
      if (mounted && _name.text.isEmpty) _name.text = name;
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _enter(Future<void> Function(String name) action) async {
    final name = _name.text.trim();
    final messenger = ScaffoldMessenger.of(context);
    if (name.isEmpty) {
      messenger.showSnackBar(
          const SnackBar(content: Text('Напишите, как вас зовут.')));
      return;
    }
    setState(() => _busy = true);
    try {
      await action(name);
    } catch (error) {
      messenger.showSnackBar(SnackBar(content: Text('$error')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rooms = RoomService.instance;
    return Scaffold(
      backgroundColor: FlowLyUi.background,
      appBar: AppBar(
        title: const Text('Слушать вместе'),
        backgroundColor: FlowLyUi.background,
        surfaceTintColor: Colors.transparent,
      ),
      body: ListenableBuilder(
        listenable: rooms,
        builder: (context, _) {
          final state = rooms.state;
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: state == null ? _entrance(rooms) : _room(rooms, state),
          );
        },
      ),
    );
  }

  List<Widget> _entrance(RoomService rooms) => [
        const Text(
          'Один создаёт комнату, остальные входят по коду. Музыка у всех '
          'играет как у хозяина, а треки в очередь может предлагать каждый.',
          style: TextStyle(color: Colors.white60, height: 1.4),
        ),
        if (rooms.message != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(rooms.message!),
          ),
        const SizedBox(height: 16),
        TextField(
          controller: _name,
          maxLength: 40,
          decoration: flowLyInput('Ваше имя'),
        ),
        const SizedBox(height: 8),
        FilledButton(
          onPressed: _busy ? null : () => _enter(rooms.create),
          child: const Text('Создать комнату'),
        ),
        const SizedBox(height: 28),
        TextField(
          controller: _code,
          maxLength: 6,
          textCapitalization: TextCapitalization.characters,
          decoration: flowLyInput('Код комнаты'),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: _busy
              ? null
              : () => _enter((name) => rooms.join(_code.text, name)),
          child: const Text('Войти по коду'),
        ),
      ];

  List<Widget> _room(RoomService rooms, RoomState state) {
    final player = PlayerController.instance;
    final shown = [
      if (state.isHost)
        ...player.queue.skip(player.currentQueueIndex + 1).take(20)
      else
        ...state.upcoming
            .map(player.trackFromShared)
            .whereType<PlayerTrack>(),
    ];
    final current = state.isHost
        ? player.currentTrack
        : player.trackFromShared(state.track);
    return [
      const Text('Код комнаты', style: TextStyle(color: Colors.white60)),
      Text(
        state.code,
        style: TextStyle(
          fontSize: 40,
          fontWeight: FontWeight.w800,
          letterSpacing: 4,
          color: FlowLyAccent.color,
        ),
      ),
      const SizedBox(height: 8),
      FilledButton.icon(
        onPressed: () => SharePlus.instance.share(ShareParams(
          title: 'FlowLy',
          text: 'Слушаем вместе в FlowLy. Код комнаты: ${state.code}',
        )),
        icon: const Icon(Icons.person_add_rounded),
        label: const Text('Пригласить друзей'),
      ),
      if (rooms.message != null)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(rooms.message!,
              style: const TextStyle(color: Colors.white60)),
        ),
      _title('Участники'),
      for (final member in state.members)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.person_rounded),
          title: Text('${member['name']}'),
          trailing: member['host'] == true
              ? const Text('хозяин', style: TextStyle(color: Colors.white54))
              : null,
        ),
      _title('Сейчас играет'),
      Text(current == null || current.title.isEmpty
          ? 'Хозяин ещё ничего не включил.'
          : '${current.artist} — ${current.title}'),
      _title('Общая очередь'),
      if (!state.isHost)
        const Padding(
          padding: EdgeInsets.only(bottom: 8),
          child: Text(
            'Чтобы предложить трек, задержите на нём палец и выберите '
            '«Добавить в комнату».',
            style: TextStyle(color: Colors.white54, fontSize: 13),
          ),
        ),
      for (final track in shown)
        ListTile(
          contentPadding: EdgeInsets.zero,
          title:
              Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(track.artist,
              maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      const SizedBox(height: 20),
      OutlinedButton(
        onPressed: rooms.leave,
        child: Text(state.isHost ? 'Закрыть комнату' : 'Выйти из комнаты'),
      ),
    ];
  }

  Widget _title(String text) => Padding(
        padding: const EdgeInsets.only(top: 24, bottom: 8),
        child: Text(text,
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
      );
}
