import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../player/player_controller.dart';

/// Saving playlists and favorites to a file, and bringing them back.
class BackupSection extends StatelessWidget {
  const BackupSection({super.key, required this.onRestored});

  final VoidCallback onRestored;

  static void _say(BuildContext context, String message) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _save(BuildContext context) async {
    try {
      final folder = await getTemporaryDirectory();
      final day = DateTime.now().toIso8601String().substring(0, 10);
      final file = File('${folder.path}/flowly-backup-$day.json');
      await file.writeAsString(PlayerController.instance.exportBackup());
      await SharePlus.instance.share(ShareParams(files: [XFile(file.path)]));
    } catch (_) {
      if (context.mounted) _say(context, 'Не удалось создать копию');
    }
  }

  Future<void> _restore(BuildContext context) async {
    try {
      final file = await openFile();
      if (file == null) return;
      if (await file.length() > 20 * 1024 * 1024) {
        throw const FormatException('Файл слишком большой.');
      }
      final added = await PlayerController.instance.restoreBackup(
        await file.readAsString(),
      );
      onRestored();
      if (context.mounted) _say(context, 'Восстановлено треков: $added');
    } on FormatException catch (error) {
      if (context.mounted) _say(context, error.message);
    } catch (_) {
      if (context.mounted) _say(context, 'Не удалось прочитать файл');
    }
  }

  Widget _row(IconData icon, String title, String subtitle, VoidCallback onTap) =>
      ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Container(
          width: 42,
          height: 42,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: const Color(0xFF1A1C21),
            borderRadius: BorderRadius.circular(13),
          ),
          child: Icon(icon, size: 21, color: Colors.white70),
        ),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(subtitle,
            style: const TextStyle(color: Color(0xFF9B9DA4))),
        trailing: const Icon(Icons.chevron_right_rounded,
            color: Color(0xFF8E8E8E)),
        onTap: onTap,
      );

  @override
  Widget build(BuildContext context) => Column(
        children: [
          _row(
            Icons.backup_outlined,
            'Сохранить копию',
            'Плейлисты, избранное и настройки в файл',
            () => _save(context),
          ),
          _row(
            Icons.restore_rounded,
            'Восстановить из файла',
            'Добавит к тому, что уже есть',
            () => _restore(context),
          ),
        ],
      );
}
