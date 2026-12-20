import 'package:flutter/material.dart';

import '../auth/auth_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  static const _background = Color(0xFF08090B);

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
          key: const ValueKey('settings-list'),
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
          children: [
            const _SettingsSectionTitle('Аккаунт'),
            const SizedBox(height: 8),
            _SettingsRow(
              icon: Icons.account_circle_outlined,
              title: 'Аккаунт FlowLy',
              subtitle: 'Регистрация, вход и восстановление пароля',
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const AuthScreen(),
                ),
              ),
            ),
            const SizedBox(height: 24),
            const _SettingsSectionTitle('Приложение'),
            const SizedBox(height: 8),
            const _SettingsRow(
              icon: Icons.palette_outlined,
              title: 'Внешний вид',
              subtitle: 'Настройки оформления FlowLy',
            ),
            const _SettingsRow(
              icon: Icons.language_rounded,
              title: 'Язык',
              subtitle: 'Русский',
            ),
            const SizedBox(height: 24),
            const _SettingsSectionTitle('Воспроизведение'),
            const SizedBox(height: 8),
            const _SettingsRow(
              icon: Icons.high_quality_outlined,
              title: 'Качество звука',
              subtitle: 'Настройка станет доступна после подключения аудиосервиса',
            ),
            const SizedBox(height: 24),
            const _SettingsSectionTitle('Уведомления'),
            const SizedBox(height: 8),
            const _SettingsRow(
              icon: Icons.notifications_none_rounded,
              title: 'Уведомления',
              subtitle: 'Настройка появится после подключения сервера',
            ),
            const SizedBox(height: 24),
            const _SettingsSectionTitle('Информация'),
            const SizedBox(height: 8),
            const _SettingsRow(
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
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => ListTile(
        onTap: onTap,
        trailing: onTap == null
            ? null
            : const Icon(
                Icons.chevron_right_rounded,
                color: Color(0xFF8E8E8E),
              ),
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
          style: const TextStyle(color: Color(0xFF9B9DA4)),
        ),
      );
}
