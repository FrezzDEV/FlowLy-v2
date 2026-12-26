import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/theme/flowly_ui.dart';
import 'ui_plugin.dart';

/// Installed plugins, applied from top to bottom: a later one wins.
class PluginStore extends ChangeNotifier {
  PluginStore._();
  static final instance = PluginStore._();

  static const _key = 'flowly.plugins.v1';

  final List<UiPlugin> _plugins = [];
  final Set<String> _enabled = {};

  List<UiPlugin> get plugins => List.unmodifiable(_plugins);
  bool isEnabled(String id) => _enabled.contains(id);

  Future<void> initialize() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final saved = jsonDecode(preferences.getString(_key) ?? '[]');
      _plugins.clear();
      _enabled.clear();
      for (final item in saved as List) {
        try {
          final plugin = UiPlugin.parse(item['source'] as String);
          _plugins.add(plugin);
          if (item['enabled'] == true) _enabled.add(plugin.id);
        } catch (_) {
          // A plugin that no longer reads is left out.
        }
      }
    } catch (_) {
      // The app keeps its own design.
    }
    _publish();
  }

  /// Adds a plugin, or replaces the one with the same id, and turns it on.
  Future<UiPlugin> install(String source) async {
    final plugin = UiPlugin.parse(source);
    final index = _plugins.indexWhere((item) => item.id == plugin.id);
    if (index >= 0) {
      _plugins[index] = plugin;
    } else {
      _plugins.add(plugin);
    }
    _enabled.add(plugin.id);
    await _changed();
    return plugin;
  }

  Future<void> setEnabled(String id, bool value) async {
    value ? _enabled.add(id) : _enabled.remove(id);
    await _changed();
  }

  Future<void> remove(String id) async {
    _plugins.removeWhere((item) => item.id == id);
    _enabled.remove(id);
    await _changed();
  }

  void _publish() {
    var style = const UiStyle();
    for (final plugin in _plugins) {
      if (_enabled.contains(plugin.id)) style = plugin.apply(style);
    }
    FlowLyUi.style.value = style;
    notifyListeners();
  }

  Future<void> _changed() async {
    _publish();
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(
      _key,
      jsonEncode([
        for (final plugin in _plugins)
          {'source': plugin.source, 'enabled': _enabled.contains(plugin.id)},
      ]),
    );
  }
}
