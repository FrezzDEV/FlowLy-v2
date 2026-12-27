import 'package:flutter/material.dart';

import '../../core/settings/playback_settings.dart';
import '../../core/ui/flowly_sheet.dart';
import '../player/player_controller.dart';

const _subtitle = TextStyle(color: Color(0xFF9B9DA4));

Widget _icon(IconData icon) => Container(
      width: 42,
      height: 42,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: const Color(0xFF1A1C21),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Icon(icon, size: 21, color: Colors.white70),
    );

Widget _row(IconData icon, String title, String subtitle, {VoidCallback? onTap}) =>
    ListTile(
      contentPadding: EdgeInsets.zero,
      leading: _icon(icon),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(subtitle, style: _subtitle),
      trailing: onTap == null
          ? null
          : const Icon(Icons.chevron_right_rounded, color: Color(0xFF8E8E8E)),
      onTap: onTap,
    );

Widget _switch(IconData icon, String title, String subtitle, bool value,
        ValueChanged<bool> onChanged) =>
    SwitchListTile(
      contentPadding: EdgeInsets.zero,
      secondary: _icon(icon),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(subtitle, style: _subtitle),
      value: value,
      onChanged: onChanged,
    );

/// Sound quality, traffic saving and the fade between tracks.
class PlaybackSection extends StatelessWidget {
  const PlaybackSection({super.key});

  static String _fadeLabel(int seconds) =>
      seconds == 0 ? 'Выключен' : '$seconds с';

  @override
  Widget build(BuildContext context) {
    final settings = PlaybackSettings.instance;
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) => Column(
        children: [
          _row(
            Icons.high_quality_outlined,
            'Качество звука',
            settings.quality.label,
            onTap: () => showOptionsSheet(
              context,
              title: 'Качество звука',
              options: [
                for (final quality in AudioQuality.values)
                  SheetOption(
                    quality.label,
                    description: quality.description,
                    selected: quality == settings.quality,
                    onTap: () => settings.setQuality(quality),
                  ),
              ],
            ),
          ),
          _switch(
            Icons.data_saver_on_rounded,
            'Экономить мобильный трафик',
            'В мобильной сети играть в низком качестве',
            settings.dataSaver,
            settings.setDataSaver,
          ),
          _row(
            Icons.swap_horiz_rounded,
            'Плавный переход',
            _fadeLabel(settings.fadeSeconds),
            onTap: () => showOptionsSheet(
              context,
              title: 'Плавный переход',
              subtitle: 'Трек затихает в конце, следующий плавно нарастает',
              options: [
                for (final seconds in const [0, 3, 6, 9])
                  SheetOption(
                    _fadeLabel(seconds),
                    selected: seconds == settings.fadeSeconds,
                    onTap: () => settings.setFadeSeconds(seconds),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Space taken by downloads, cleanup and the Wi-Fi auto-download.
class OfflineSection extends StatelessWidget {
  const OfflineSection({super.key});

  static String _size(int bytes) => bytes < 1024 * 1024 * 1024
      ? '${(bytes / (1024 * 1024)).toStringAsFixed(0)} МБ'
      : '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} ГБ';

  Future<void> _confirm(
    BuildContext context,
    String title,
    bool offlineOnly,
  ) async {
    final confirmed = await showFlowLySheet<bool>(
      context,
      (sheetContext) => FlowLySheet(
        title: title,
        subtitle: 'Файлы будут удалены с телефона.',
        actionLabel: 'Удалить',
        onAction: () => Navigator.pop(sheetContext, true),
        children: const [],
      ),
    );
    if (confirmed == true) {
      await PlayerController.instance.removeAllDownloads(
        offlineOnly: offlineOnly,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final player = PlayerController.instance;
    final settings = PlaybackSettings.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([player, settings]),
      builder: (context, _) {
        final count = player.savedTracks
            .map((track) => track.localAudioPath)
            .whereType<String>()
            .toSet()
            .length;
        return Column(
          children: [
            FutureBuilder<int>(
              future: player.downloadedBytes(),
              builder: (context, snapshot) => _row(
                Icons.sd_storage_outlined,
                'Занято',
                '${_size(snapshot.data ?? 0)} · треков: $count',
              ),
            ),
            _switch(
              Icons.wifi_rounded,
              'Автодокачка по Wi-Fi',
              'Держать ${PlayerController.offlineBatch} рекомендаций офлайн',
              settings.autoOffline,
              (value) {
                settings.setAutoOffline(value);
                if (value) player.topUpOffline();
              },
            ),
            _row(
              Icons.cleaning_services_outlined,
              'Очистить офлайн-рекомендации',
              'Скачанные вручную останутся',
              onTap: () => _confirm(context, 'Очистить рекомендации?', true),
            ),
            _row(
              Icons.delete_outline_rounded,
              'Удалить все загрузки',
              'Освободить всё место',
              onTap: () => _confirm(context, 'Удалить все загрузки?', false),
            ),
          ],
        );
      },
    );
  }
}
