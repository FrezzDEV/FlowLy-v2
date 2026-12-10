import 'package:flutter/material.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  static const _background = Color(0xFF08090B);
  static const _muted = Color(0xFF9B9DA4);

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: _background,
        appBar: AppBar(
          automaticallyImplyLeading: false,
          title: const Text(
            'Настройки',
            style: TextStyle(fontSize: 25, fontWeight: FontWeight.w800),
          ),
          backgroundColor: _background,
          surfaceTintColor: Colors.transparent,
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
          children: const [
            _SettingsSectionTitle('Приложение'),
            SizedBox(height: 8),
            _SettingsRow(
              icon: Icons.palette_outlined,
              title: 'Внешний вид',
              subtitle: 'Настройки оформления FlowLy',
            ),
            _SettingsRow(
              icon: Icons.language_rounded,
              title: 'Язык',
              subtitle: 'Русский',
            ),
            SizedBox(height: 24),
            _SettingsSectionTitle('Воспроизведение'),
            SizedBox(height: 8),
            _SettingsRow(
              icon: Icons.high_quality_outlined,
              title: 'Качество звука',
              subtitle: 'Настройка станет доступна после подключения аудиосервиса',
            ),
            SizedBox(height: 24),
            _SettingsSectionTitle('Уведомления'),
            SizedBox(height: 8),
            _SettingsRow(
              icon: Icons.notifications_none_rounded,
              title: 'Уведомления',
              subtitle: 'Настройка появится после подключения сервера',
            ),
            SizedBox(height: 24),
            _SettingsSectionTitle('Информация'),
            SizedBox(height: 8),
            _SettingsRow(
              icon: Icons.info_outline_rounded,
              title: 'О приложении',
              subtitle: 'FlowLy · 0.1.0',
            ),
          ],
        ),
      );
}

class _SettingsSectionTitle extends StatelessWidget {
  const _SettingsSectionTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Text(
        title,
        style: const TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w700,
        ),
      );
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => ListTile(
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
        title: Text(
          title,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          subtitle,
          style: const TextStyle(color: _SettingsScreenMuted.color),
        ),
      );
}

class _SettingsScreenMuted {
  static const color = Color(0xFF9B9DA4);
}
