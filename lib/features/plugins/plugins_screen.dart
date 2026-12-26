import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/theme/flowly_ui.dart';
import '../../core/ui/flowly_sheet.dart';
import 'plugin_store.dart';

const examplePlugin = '''
{
  "flowlyPlugin": 1,
  "id": "my-theme",
  "name": "Моя тема",
  "author": "Я",
  "description": "Фиолетовая тема",
  "colors": {
    "accent": "#B388FF",
    "background": "#0D0915",
    "surface": "#1B1430",
    "navigationBar": "#120D20",
    "favorites": ["#FF4081", "#7C4DFF"],
    "downloads": ["#00E5FF", "#2979FF"]
  },
  "text": { "font": "Roboto", "scale": 1.0 },
  "home": {
    "sections": ["recent", "releases", "popular", "mix", "history"],
    "recentColumns": 3,
    "tileRadius": 20,
    "titles": { "recent": "Быстрый доступ" }
  }
}
''';

const _guide = '''
Плагин это текстовый файл .json. Скопируйте пример, измените значения и вставьте обратно.

Обязательно: flowlyPlugin (всегда 1), id (латиницей) и name. Остальное по желанию.

colors: accent, background, surface, navigationBar в виде "#RRGGBB" (фоны только тёмные); favorites и downloads из 2–4 цветов.

text: font (Roboto, serif, monospace, casual, cursive), scale от 0.85 до 1.3.

home: sections задаёт порядок разделов, пропущенный раздел скрывается: recent, releases, popular, mix, history. recentColumns от 2 до 4, tileRadius от 0 до 32, titles переименовывает разделы.
''';

class PluginsScreen extends StatelessWidget {
  const PluginsScreen({super.key});

  Future<void> _install(BuildContext context, String? source) async {
    if (source == null || source.trim().isEmpty) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final plugin = await PluginStore.instance.install(source);
      messenger.showSnackBar(
          SnackBar(content: Text('Плагин «${plugin.name}» включён')));
    } on FormatException catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  Future<void> _fromFile(BuildContext context) async {
    final file = await openFile();
    if (file == null) return;
    final text = await file.length() > 64 * 1024
        ? ' ' * (64 * 1024 + 1)
        : await file.readAsString();
    if (context.mounted) await _install(context, text);
  }

  @override
  Widget build(BuildContext context) {
    final store = PluginStore.instance;
    return Scaffold(
      backgroundColor: FlowLyUi.background,
      appBar: AppBar(
        title: const Text('Плагины'),
        backgroundColor: FlowLyUi.background,
        surfaceTintColor: Colors.transparent,
      ),
      body: ListenableBuilder(
        listenable: store,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            const Text(
              'Плагины меняют внешний вид: цвета, шрифт и главную. Код они не '
              'выполняют и к вашим данным не имеют доступа.',
              style: TextStyle(color: Colors.white60, height: 1.4),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => _fromFile(context),
              icon: const Icon(Icons.upload_file_rounded),
              label: const Text('Установить из файла'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () async {
                final data = await Clipboard.getData(Clipboard.kTextPlain);
                if (context.mounted) await _install(context, data?.text);
              },
              icon: const Icon(Icons.content_paste_rounded),
              label: const Text('Вставить из буфера'),
            ),
            const SizedBox(height: 16),
            if (store.plugins.isEmpty)
              const Text('Плагинов пока нет.',
                  style: TextStyle(color: Colors.white54)),
            for (final plugin in store.plugins)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(plugin.name),
                subtitle: Text(
                  [plugin.author, plugin.description]
                      .where((part) => part.isNotEmpty)
                      .join(' · '),
                  style: const TextStyle(color: Colors.white54),
                ),
                trailing: Switch(
                  value: store.isEnabled(plugin.id),
                  onChanged: (value) => store.setEnabled(plugin.id, value),
                ),
                onLongPress: () => showOptionsSheet(
                  context,
                  title: plugin.name,
                  options: [
                    SheetOption('Поделиться',
                        onTap: () => SharePlus.instance
                            .share(ShareParams(text: plugin.source))),
                    SheetOption('Удалить',
                        onTap: () => store.remove(plugin.id)),
                  ],
                ),
              ),
            const SizedBox(height: 28),
            const Text('Как сделать плагин',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            const Text(_guide, style: TextStyle(height: 1.45)),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(context);
                await Clipboard.setData(
                    const ClipboardData(text: examplePlugin));
                messenger.showSnackBar(
                    const SnackBar(content: Text('Пример скопирован')));
              },
              icon: const Icon(Icons.copy_rounded),
              label: const Text('Скопировать пример'),
            ),
          ],
        ),
      ),
    );
  }
}
