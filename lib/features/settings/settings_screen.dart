import '../plugins/plugins_screen.dart';
import '../../core/theme/flowly_ui.dart';
import 'dart:async';

import '../profile/profile_screen.dart';
import 'package:flutter/material.dart';

import '../../core/data/api/flowly_api_service.dart';
import '../../core/data/deezer/deezer_service.dart';
import '../../core/data/metadata/track_metadata.dart';
import '../auth/auth_screen.dart';
import '../player/player_controller.dart';
import 'artist_grid.dart';
import 'backup_section.dart';
import 'excluded_tag_chips.dart';
import 'playback_section.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  static Color get _background => FlowLyUi.background;
  static const _tagLabels = <String, String>{
    'ai': 'ИИ-треки',
    'hardstyle': 'Hardstyle',
    'hardtekk': 'Hardtekk',
    'slowed': 'Slowed',
    'speed_up': 'Speed Up',
    'reverb': 'Reverb',
    'nightcore': 'Nightcore',
    'phonk': 'Phonk',
    'funk': 'Funk',
    'remix': 'Ремиксы',
    'cover': 'Каверы',
    'parody': 'Пародии',
    'mashup': 'Mashup',
    'acoustic': 'Acoustic',
    'live': 'Live',
    'instrumental': 'Instrumental',
  };

  final _api = FlowLyApiService.instance;
  final _player = PlayerController.instance;
  final Set<String> _excludedTags = {};
  final List<String> _preferredArtists = [];
  bool _loading = true;
  bool _saving = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _loadPreferences();
  }

  Future<void> _loadPreferences() async {
    _preferredArtists
      ..clear()
      ..addAll(_player.favoriteArtists);
    _excludedTags
      ..clear()
      ..addAll(_player.excludedTags);
    if (!_api.isConfigured) {
      if (mounted) setState(() {
        _loading = false;
        _loadError = 'Список любимых исполнителей сохранён на устройстве; синхронизация сервера недоступна';
      });
      return;
    }
    try {
      final data = await _api.fetchDiscoveryPreferences();
      if (!mounted) return;
      final remoteArtists = (data['preferred_artists'] as List? ?? const [])
          .whereType<String>()
          .toList(growable: false);
      final artists = remoteArtists.isEmpty && _player.favoriteArtists.isNotEmpty
          ? _player.favoriteArtists
          : remoteArtists;
      setState(() {
        _preferredArtists
          ..clear()
          ..addAll(artists);
        _excludedTags
          ..clear()
          ..addAll((data['excluded_tags'] as List? ?? const []).whereType<String>());
        _loading = false;
        _loadError = null;
      });
      unawaited(_player.setFavoriteArtists(artists));
      unawaited(_player.setExcludedTags(_excludedTags));
    } catch (_) {
      if (mounted) setState(() {
        _loading = false;
        _preferredArtists
          ..clear()
          ..addAll(_player.favoriteArtists);
        _loadError = 'Не удалось синхронизировать настройки рекомендаций; локальный список сохранён';
      });
    }
  }

  void _applyRestored() {
    if (!mounted) return;
    setState(() {
      _preferredArtists
        ..clear()
        ..addAll(_player.favoriteArtists);
      _excludedTags
        ..clear()
        ..addAll(_player.excludedTags);
    });
    unawaited(_savePreferences());
  }

  Future<void> _savePreferences() async {
    if (_saving) return;
    setState(() => _saving = true);
    await _player.setFavoriteArtists(_preferredArtists);
    await _player.setExcludedTags(_excludedTags);
    if (!_api.isConfigured) {
      if (mounted) setState(() => _saving = false);
      return;
    }
    try {
      await _api.saveDiscoveryPreferences(
        preferredArtists: List<String>.from(_preferredArtists),
        excludedTags: _excludedTags.toList(),
      );
      if (mounted) setState(() => _saving = false);
    } catch (_) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Любимые исполнители сохранены на устройстве, но не удалось синхронизировать сервер')),
        );
      }
    }
  }

  Future<void> _chooseArtists() async {
    final selected = await showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF15171B),
      builder: (_) => _ArtistPicker(initial: List<String>.from(_preferredArtists)),
    );
    if (selected == null || !mounted) return;
    setState(() {
      _preferredArtists
        ..clear()
        ..addAll(selected);
    });
    unawaited(_savePreferences());
  }

  void _toggleTag(String tag, bool excluded) {
    setState(() {
      if (excluded) {
        _excludedTags.add(tag);
      } else {
        _excludedTags.remove(tag);
      }
    });
    unawaited(_savePreferences());
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: _background,
        appBar: AppBar(
          automaticallyImplyLeading: false,
          title: const Text('Настройки', style: TextStyle(fontSize: 25, fontWeight: FontWeight.w800)),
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
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AuthScreen())),
            ),
            const SizedBox(height: 24),
            const _SettingsSectionTitle('Рекомендации'),
            const SizedBox(height: 6),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: _icon(Icons.person_search_rounded),
              title: const Text('Любимые исполнители', style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(
                _preferredArtists.isEmpty ? 'Выбери артистов для настройки музыкального вкуса' : _preferredArtists.join(', '),
                maxLines: 2, overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Color(0xFF9B9DA4)),
              ),
              trailing: const Icon(Icons.chevron_right_rounded, color: Color(0xFF8E8E8E)),
              onTap: _chooseArtists,
            ),
            const SizedBox(height: 12),
            const Text('Не рекомендовать', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            const Text('Отмеченное не попадёт в рекомендации.', style: TextStyle(color: Color(0xFF92949B), fontSize: 13)),
            const SizedBox(height: 10),
            if (_loading)
              const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
            else ...[
              if (_loadError != null)
                Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(_loadError!, style: const TextStyle(color: Colors.orangeAccent, fontSize: 12))),
              ExcludedTagChips(
                labels: _tagLabels,
                excluded: _excludedTags,
                onChanged: _toggleTag,
              ),
            ],
            if (_saving) const LinearProgressIndicator(minHeight: 2, color: Colors.white54),
            const SizedBox(height: 24),
            const _SettingsSectionTitle('Приложение'),
            const SizedBox(height: 8),
            _SettingsRow(
              icon: Icons.insights_rounded,
              title: 'Музыкальный профиль',
              subtitle: 'Жанры, исполнители и время прослушивания',
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const ProfileScreen()),
              ),
            ),
            _SettingsRow(
              icon: Icons.extension_rounded,
              title: 'Плагины',
              subtitle: 'Изменить внешний вид и создать свой плагин',
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const PluginsScreen()),
              ),
            ),
            const _SettingsRow(icon: Icons.palette_outlined, title: 'Внешний вид', subtitle: 'Настройки оформления FlowLy'),
            const _SettingsRow(icon: Icons.language_rounded, title: 'Язык', subtitle: 'Русский'),
            const SizedBox(height: 24),
            const _SettingsSectionTitle('Воспроизведение'),
            const SizedBox(height: 8),
            const PlaybackSection(),
            const SizedBox(height: 24),
            const _SettingsSectionTitle('Офлайн'),
            const SizedBox(height: 8),
            const OfflineSection(),
            const SizedBox(height: 24),
            const _SettingsSectionTitle('Резервная копия'),
            const SizedBox(height: 8),
            BackupSection(onRestored: _applyRestored),
            const SizedBox(height: 24),
            const _SettingsSectionTitle('Уведомления'),
            const SizedBox(height: 8),
            const _SettingsRow(icon: Icons.notifications_none_rounded, title: 'Уведомления', subtitle: 'Настройка появится после подключения сервера'),
            const SizedBox(height: 24),
            const _SettingsSectionTitle('Информация'),
            const SizedBox(height: 8),
            const _SettingsRow(icon: Icons.info_outline_rounded, title: 'О приложении', subtitle: 'FlowLy · 0.1.0'),
          ],
        ),
      );

  Widget _icon(IconData icon) => Container(
        width: 42, height: 42, alignment: Alignment.center,
        decoration: BoxDecoration(color: const Color(0xFF1A1C21), borderRadius: BorderRadius.circular(13)),
        child: Icon(icon, size: 21, color: Colors.white70),
      );
}

class _ArtistPicker extends StatefulWidget {
  const _ArtistPicker({required this.initial});
  final List<String> initial;

  @override
  State<_ArtistPicker> createState() => _ArtistPickerState();
}

class _ArtistPickerState extends State<_ArtistPicker> {
  final _controller = TextEditingController();
  final _api = FlowLyApiService.instance;
  late final List<String> _selected = List<String>.from(widget.initial);
  Timer? _debounce;
  List<Map<String, dynamic>> _results = [];
  late List<Map<String, dynamic>> _suggestions = [
    for (final name in widget.initial) <String, dynamic>{'name': name},
  ];
  bool _loading = false;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _loadSuggestions();
  }

  Future<void> _loadSuggestions() async {
    final chosen = await Future.wait(widget.initial.map(
      (name) => TrackMetadataService.instance.resolveArtist(ArtistCredit(name)),
    ));
    var popular = const <Map<String, dynamic>>[];
    try {
      popular = await DeezerService.instance.fetchPopularArtists();
    } catch (_) {
      // The listening history still gives suggestions.
    }
    if (!mounted) return;
    setState(() {
      _suggestions = suggestedArtists(
        chosen: [
          for (var i = 0; i < chosen.length; i++)
            <String, dynamic>{
              'name': widget.initial[i],
              'picture_medium': chosen[i].picture,
            },
        ],
        history: PlayerController.instance.recentlyPlayed,
        popular: popular,
      );
    });
  }

  void _toggle(String name) => setState(() {
        if (!_selected.remove(name) && name.isNotEmpty && _selected.length < 50) {
          _selected.add(name);
        }
      });

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _search(String value) {
    _debounce?.cancel();
    final query = value.trim();
    final request = ++_request;
    if (query.isEmpty) {
      setState(() { _results = []; _loading = false; });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 300), () async {
      setState(() => _loading = true);
      var result = <Map<String, dynamic>>[];
      if (_api.isConfigured) {
        try {
          result = await _api.searchArtists(query);
        } catch (_) {
          // Deezer search is available as a direct fallback.
        }
      }
      if (result.isEmpty) {
        try {
          result = await DeezerService.instance.searchArtists(query);
        } catch (_) {
          // Keep the picker usable and show an empty state if both fail.
        }
      }
      if (mounted && request == _request) {
        setState(() { _results = result; _loading = false; });
      }
    });
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 18, 20, MediaQuery.viewInsetsOf(context).bottom + 16),
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * .78,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  const Expanded(child: Text('Любимые исполнители', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800))),
                  TextButton(onPressed: () => Navigator.pop(context, _selected), child: const Text('Готово', style: TextStyle(color: Colors.white))),
                ]),
                TextField(controller: _controller, onChanged: _search, decoration: const InputDecoration(hintText: 'Найти исполнителя', prefixIcon: Icon(Icons.search))),
                const SizedBox(height: 12),
                if (_loading) const LinearProgressIndicator(),
                Expanded(
                  child: ArtistGrid(
                    artists: _controller.text.trim().isEmpty
                        ? _suggestions
                        : _results,
                    selected: _selected,
                    onTap: _toggle,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}

class _SettingsSectionTitle extends StatelessWidget {
  const _SettingsSectionTitle(this.title);
  final String title;
  @override
  Widget build(BuildContext context) => Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700));
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({required this.icon, required this.title, required this.subtitle, this.onTap});
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => ListTile(
        onTap: onTap,
        trailing: onTap == null ? null : const Icon(Icons.chevron_right_rounded, color: Color(0xFF8E8E8E)),
        contentPadding: EdgeInsets.zero,
        leading: Container(
          width: 42, height: 42, alignment: Alignment.center,
          decoration: BoxDecoration(color: const Color(0xFF1A1C21), borderRadius: BorderRadius.circular(13)),
          child: Icon(icon, size: 21, color: Colors.white70),
        ),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(subtitle, style: const TextStyle(color: Color(0xFF9B9DA4)),
        ),
      );
}
