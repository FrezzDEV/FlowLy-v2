import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/theme/flowly_accent.dart';
import '../../core/ui/flowly_skeleton.dart';

import '../../core/storage/local_image_storage.dart';
import '../player/player_controller.dart';
import '../player/draggable_player.dart';

Future<MusicPlaylist?> showCreatePlaylistDialog(
  BuildContext context, {
  PlayerTrack? initialTrack,
}) async {
  final name = await showDialog<String>(
    context: context,
    useRootNavigator: true,
    builder: (_) => const _CreatePlaylistDialog(),
  );

  if (name == null || name.trim().isEmpty || !context.mounted) return null;
  return PlayerController.instance.createPlaylist(
    name,
    initialTrack: initialTrack,
  );
}

Future<void> showImportPlaylistDialog(BuildContext context) =>
    showDialog<void>(
      context: context,
      useRootNavigator: true,
      builder: (_) => const _ImportPlaylistDialog(),
    );

class _ImportPlaylistDialog extends StatefulWidget {
  const _ImportPlaylistDialog();

  @override
  State<_ImportPlaylistDialog> createState() => _ImportPlaylistDialogState();
}

class _ImportPlaylistDialogState extends State<_ImportPlaylistDialog> {
  final TextEditingController _input = TextEditingController();
  final TextEditingController _name = TextEditingController();
  bool _busy = false;
  String? _message;

  @override
  void dispose() {
    _input.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _import() async {
    setState(() {
      _busy = true;
      _message = 'Ищем треки…';
    });
    String message;
    try {
      final result = await PlayerController.instance.importPlaylist(
        _input.text,
        name: _name.text,
        onProgress: (done, total) {
          if (mounted) setState(() => _message = 'Найдено: $done из $total…');
        },
      );
      message = 'Плейлист «${result.name}»: добавлено ${result.added}.';
      if (result.missing.isNotEmpty) {
        message += '\nНе найдено (${result.missing.length}):\n'
            '${result.missing.join('\n')}';
      }
    } on FormatException catch (error) {
      message = error.message;
    } catch (_) {
      message = 'Не удалось импортировать. Проверьте сеть и ссылку.';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _message = message;
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Перенести плейлист'),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _input,
                minLines: 3,
                maxLines: 6,
                enabled: !_busy,
                decoration: const InputDecoration(
                  hintText:
                      'Ссылка на плейлист YouTube Music или Deezer, CSV или строки «Артист - Название»',
                  hintMaxLines: 3,
                ),
              ),
              TextField(
                controller: _name,
                enabled: !_busy,
                decoration: const InputDecoration(
                  hintText: 'Название (необязательно)',
                ),
              ),
              if (_message != null) ...[
                const SizedBox(height: 16),
                Text(_message!),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Закрыть'),
        ),
        TextButton(
          onPressed: _busy ? null : _import,
          child: const Text('Перенести'),
        ),
      ],
    );
  }
}

class _CreatePlaylistDialog extends StatefulWidget {
  const _CreatePlaylistDialog();

  @override
  State<_CreatePlaylistDialog> createState() => _CreatePlaylistDialogState();
}

class _CreatePlaylistDialogState extends State<_CreatePlaylistDialog> {
  final TextEditingController _nameController = TextEditingController();

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _nameController.text.trim();
    if (name.isEmpty) return;
    Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        backgroundColor: const Color(0xFF191A20),
        title: const Text('Новый плейлист'),
        content: TextField(
          controller: _nameController,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          maxLength: 40,
          decoration: const InputDecoration(
            hintText: 'Название плейлиста',
            counterText: '',
          ),
          onSubmitted: (_) => _submit(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: _submit,
            child: const Text('Создать'),
          ),
        ],
      );
}


Future<void> showEditPlaylistDialog(
  BuildContext context,
  String playlistId,
) async {
  final controller = PlayerController.instance;
  final playlist = controller.playlistById(playlistId);
  if (playlist == null || playlist.isSystem) return;

  final result = await showDialog<_PlaylistEditResult>(
    context: context,
    useRootNavigator: true,
    builder: (_) => _EditPlaylistDialog(playlist: playlist),
  );
  if (result == null || !context.mounted) return;

  try {
    await controller.updatePlaylistDetails(
      playlistId,
      name: result.name,
      coverPath: result.coverPath,
      clearCoverPath: result.clearCoverPath,
    );
  } on FormatException catch (error) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(error.message.toString())),
    );
  }
}

class _PlaylistEditResult {
  const _PlaylistEditResult({
    required this.name,
    required this.coverPath,
    required this.clearCoverPath,
  });

  final String name;
  final String? coverPath;
  final bool clearCoverPath;
}

class _EditPlaylistDialog extends StatefulWidget {
  const _EditPlaylistDialog({required this.playlist});

  final MusicPlaylist playlist;

  @override
  State<_EditPlaylistDialog> createState() => _EditPlaylistDialogState();
}

class _EditPlaylistDialogState extends State<_EditPlaylistDialog> {
  late final TextEditingController _nameController =
      TextEditingController(text: widget.playlist.name);
  late String? _coverPath = widget.playlist.coverPath;
  bool _clearCoverPath = false;
  String? _errorText;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _pickCover() async {
    try {
      final path =
          await LocalImageStorage.pickAndPersistImage(folder: 'playlist_covers');
      if (!mounted || path == null) return;
      setState(() {
        _coverPath = path;
        _clearCoverPath = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _errorText = 'Не удалось открыть галерею.');
    }
  }

  void _submit() {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _errorText = 'Введите название плейлиста.');
      return;
    }
    Navigator.of(context).pop(
      _PlaylistEditResult(
        name: name,
        coverPath: _coverPath,
        clearCoverPath: _clearCoverPath,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        backgroundColor: const Color(0xFF191A20),
        title: const Text('Изменить плейлист'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _nameController,
                autofocus: true,
                maxLength: 40,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  labelText: 'Название',
                  counterText: '',
                  errorText: _errorText,
                ),
                onSubmitted: (_) => _submit(),
              ),
              const SizedBox(height: 12),
              if (_coverPath != null && !_clearCoverPath) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    width: 112,
                    height: 112,
                    child: Image.file(
                      File(_coverPath!),
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const ColoredBox(
                        color: Color(0xFF282A31),
                        child: Center(
                          child: Icon(Icons.broken_image_outlined),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              OutlinedButton.icon(
                onPressed: _pickCover,
                icon: const Icon(Icons.photo_library_outlined),
                label: Text(
                  _coverPath != null && !_clearCoverPath
                      ? 'Заменить обложку'
                      : 'Выбрать обложку',
                ),
              ),
              if (_coverPath != null && !_clearCoverPath)
                TextButton.icon(
                  onPressed: () => setState(() {
                    _clearCoverPath = true;
                    _coverPath = null;
                  }),
                  icon: const Icon(Icons.delete_outline_rounded),
                  label: const Text('Убрать обложку'),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: _submit,
            child: const Text('Сохранить'),
          ),
        ],
      );
}

Future<void> showSaveTrackToPlaylistSheet(
  BuildContext context,
  PlayerTrack track,
) async {
  final controller = PlayerController.instance;
  await showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.66,
      minChildSize: 0.40,
      maxChildSize: 0.92,
      builder: (context, scrollController) => AnimatedBuilder(
        animation: controller,
        builder: (context, _) => Material(
        color: const Color(0xFF17181D),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        clipBehavior: Clip.antiAlias,
        child: ListView(
          controller: scrollController,
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 28),
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            const SizedBox(height: 20),
            const Text(
              'Сохранить в плейлист',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              track.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white60),
            ),
            const SizedBox(height: 18),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: FlowLyAccent.color.withValues(alpha: .16),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(Icons.add_rounded, color: FlowLyAccent.color),
              ),
              title: const Text('Создать новый плейлист'),
              onTap: () async {
                // Keep the picker mounted under the dialog. The current track
                // is added as part of creation, so the new playlist is ready
                // immediately when the dialog closes.
                await showCreatePlaylistDialog(
                  context,
                  initialTrack: track,
                );
              },
            ),
            const Divider(color: Colors.white12),
            // Keep system playlists first and show the newest custom
            // playlists near the top, where they remain visible after creation.
            for (final playlist in [
              ...controller.playlists.where(
                (item) => item.id == PlayerController.favoritesPlaylistId,
              ),
              ...controller.playlists
                  .where(
                    (item) =>
                        !item.isSystem &&
                        item.id != PlayerController.downloadsPlaylistId,
                  )
                  .toList()
                  .reversed,
            ])
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: playlist.id == PlayerController.favoritesPlaylistId
                        ? const Color(0xFF793A6D)
                        : const Color(0xFF282A31),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: playlist.coverPath == null
                      ? Icon(
                          playlist.id == PlayerController.favoritesPlaylistId
                              ? Icons.favorite_rounded
                              : playlist.id == PlayerController.downloadsPlaylistId
                                  ? Icons.download_rounded
                                  : Icons.queue_music_rounded,
                          color: Colors.white70,
                          size: 24,
                        )
                      : ClipRRect(
                          borderRadius: BorderRadius.circular(13),
                          child: Image.file(
                            File(playlist.coverPath!),
                            width: 46,
                            height: 46,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) =>
                                const FlowLyArtworkSkeleton(
                              size: 46,
                              radius: 13,
                            ),
                          ),
                        ),
                ),
                title: Text(playlist.name),
                subtitle: Text('${playlist.tracks.length} треков'),
                trailing: Icon(
                  playlist.tracks.any(
                    (item) =>
                        item.title == track.title &&
                        item.artist == track.artist,
                  )
                      ? Icons.check_circle_rounded
                      : Icons.add_circle_outline_rounded,
                  color: FlowLyAccent.color,
                ),
                onTap: () async {
                  final alreadyInPlaylist = playlist.tracks.any(
                    (item) =>
                        item.title == track.title &&
                        item.artist == track.artist,
                  );
                  if (alreadyInPlaylist) {
                    await controller.removeTrackFromPlaylist(playlist.id, track);
                  } else {
                    await controller.addTrackToPlaylist(playlist.id, track);
                  }
                  // Keep the picker open so the same row can toggle membership.
                },
              ),
          ],
        ),
        ),
      ),
    ),
  );
}

Future<void> showPlaylistDetailsSheet(
  BuildContext context,
  String playlistId,
) async {
  final controller = PlayerController.instance;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (sheetContext) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.74,
      minChildSize: 0.40,
      maxChildSize: 0.94,
      builder: (context, scrollController) => AnimatedBuilder(
        animation: controller,
        builder: (context, _) {
          final playlist = controller.playlistById(playlistId);
          if (playlist == null) return const SizedBox.shrink();
          return Material(
            color: const Color(0xFF17181D),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 20, 12, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              playlist.name,
                              style: const TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${playlist.tracks.length} треков',
                              style: const TextStyle(color: Colors.white60),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Закрыть',
                        onPressed: () => Navigator.of(sheetContext).pop(),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                ),
                const Divider(color: Colors.white12, height: 1),
                Expanded(
                  child: playlist.tracks.isEmpty
                      ? ListView(
                          controller: scrollController,
                          padding: const EdgeInsets.all(28),
                          children: const [
                            SizedBox(height: 30),
                            Icon(
                              Icons.queue_music_rounded,
                              size: 52,
                              color: Colors.white38,
                            ),
                            SizedBox(height: 14),
                            Center(
                              child: Text(
                                'Плейлист пока пуст',
                                style: TextStyle(
                                  color: Colors.white70,
                                  fontSize: 16,
                                ),
                              ),
                            ),
                            SizedBox(height: 6),
                            Center(
                              child: Text(
                                'Добавляйте сюда треки через меню плеера.',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: Colors.white54),
                              ),
                            ),
                          ],
                        )
                      : ListView.builder(
                          controller: scrollController,
                          padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                          itemCount: playlist.tracks.length,
                          itemBuilder: (context, index) {
                            final track = playlist.tracks[index];
                            return Dismissible(
                              key: ValueKey(
                                '$playlistId:${track.title}:${track.artist}',
                              ),
                              direction: DismissDirection.endToStart,
                              background: Container(
                                alignment: Alignment.centerRight,
                                padding: const EdgeInsets.only(right: 22),
                                color: Colors.red.withValues(alpha: .2),
                                child: const Icon(
                                  Icons.delete_outline_rounded,
                                  color: Colors.redAccent,
                                ),
                              ),
                              onDismissed: (_) =>
                                  controller.removeTrackFromPlaylist(
                                playlistId,
                                track,
                              ),
                              child: ListTile(
                                leading: const FlowLyArtworkSkeleton(
                                  size: 46,
                                  radius: 10,
                                ),
                                title: Text(track.title),
                                subtitle: Text(track.artist),
                                onTap: () {
                                  controller.playTrack(track, queue: playlist.tracks);
                                  Navigator.of(sheetContext).pop();
                                  WidgetsBinding.instance.addPostFrameCallback((_) {
                                    draggablePlayerKey.currentState?.open();
                                  });
                                },
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          );
        },
      ),
    ),
  );
}
