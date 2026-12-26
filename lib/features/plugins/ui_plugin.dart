import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/theme/flowly_ui.dart';

/// A plugin is a JSON file that describes changes of the look. It holds no code.
class UiPlugin {
  const UiPlugin({
    required this.id,
    required this.name,
    required this.author,
    required this.description,
    required this.source,
    required this.changes,
  });

  static const maxBytes = 64 * 1024;
  static const fonts = {'Roboto', 'serif', 'monospace', 'casual', 'cursive'};

  final String id;
  final String name;
  final String author;
  final String description;

  /// The text it was installed from.
  final String source;

  final Map<String, dynamic> changes;

  /// Reads and checks a plugin; a mistake is explained in the exception.
  factory UiPlugin.parse(String source) {
    if (utf8.encode(source).length > maxBytes) {
      throw const FormatException('Файл плагина больше 64 КБ.');
    }
    final Object? data;
    try {
      data = jsonDecode(source.replaceFirst('\uFEFF', ''));
    } on FormatException {
      throw const FormatException(
          'Это не JSON. Проверьте запятые, кавычки и скобки.');
    }
    if (data is! Map<String, dynamic> || data['flowlyPlugin'] != 1) {
      throw const FormatException(
          'Это не плагин FlowLy: нужна строка "flowlyPlugin": 1.');
    }
    final id = '${data['id'] ?? ''}'.trim();
    final name = '${data['name'] ?? ''}'.trim();
    if (!RegExp(r'^[a-z0-9][a-z0-9._-]{1,39}$').hasMatch(id)) {
      throw const FormatException(
          '"id": от 2 до 40 знаков, латинские буквы, цифры, точка, - и _.');
    }
    if (name.isEmpty || name.length > 60) {
      throw const FormatException('"name": от 1 до 60 знаков.');
    }
    final plugin = UiPlugin(
      id: id,
      name: name,
      author: '${data['author'] ?? ''}'.trim(),
      description: '${data['description'] ?? ''}'.trim(),
      source: source,
      changes: data,
    );
    plugin.apply(const UiStyle()); // Reports wrong values at install time.
    return plugin;
  }

  /// [base] with this plugin's changes.
  UiStyle apply(UiStyle base) {
    final colors = _section('colors');
    final text = _section('text');
    final home = _section('home');
    final background = _color(colors, 'background') ?? base.background;
    final surface = _color(colors, 'surface') ?? base.surface;
    final navigation = _color(colors, 'navigationBar') ?? base.navigationBar;
    // The app's text is white, so these have to stay dark.
    for (final color in [background, surface, navigation]) {
      if (color.computeLuminance() > .2) {
        throw const FormatException(
            'Фон, карточки и нижняя панель должны быть тёмными: текст белый.');
      }
    }
    final font = text['font'] ?? base.fontFamily;
    if (font is! String || !fonts.contains(font)) {
      throw FormatException('"text.font": одно из ${fonts.join(', ')}.');
    }

    var sections = base.homeSections;
    final wanted = home['sections'];
    if (wanted != null) {
      if (wanted is! List ||
          wanted.any((item) => !UiStyle.defaultSections.contains(item))) {
        throw FormatException(
            '"home.sections": список из ${UiStyle.defaultSections.join(', ')}.');
      }
      sections = {...wanted.cast<String>()}.toList();
    }

    final titles = {...base.titles};
    final renamed = home['titles'];
    if (renamed != null) {
      if (renamed is! Map) {
        throw const FormatException('"home.titles": объект с названиями.');
      }
      for (final entry in renamed.entries) {
        final title = '${entry.value}'.trim();
        if (UiStyle.defaultSections.contains(entry.key) &&
            title.isNotEmpty &&
            title.length <= 40) {
          titles['${entry.key}'] = title;
        }
      }
    }

    return UiStyle(
      accent: _color(colors, 'accent') ?? base.accent,
      background: background,
      surface: surface,
      navigationBar: navigation,
      favorites: _gradient(colors, 'favorites') ?? base.favorites,
      downloads: _gradient(colors, 'downloads') ?? base.downloads,
      fontFamily: font,
      textScale: _number(text, 'scale', base.textScale, .85, 1.3),
      homeSections: sections,
      recentColumns:
          _number(home, 'recentColumns', base.recentColumns.toDouble(), 2, 4)
              .round(),
      tileRadius: _number(home, 'tileRadius', base.tileRadius, 0, 32),
      titles: titles,
    );
  }

  Map<String, dynamic> _section(String key) {
    final value = changes[key];
    if (value == null) return const {};
    if (value is Map<String, dynamic>) return value;
    throw FormatException('"$key" должен быть объектом { ... }.');
  }

  static Color _hex(Object? value, String key) {
    final match =
        value is String ? RegExp(r'^#([0-9a-fA-F]{6})$').firstMatch(value) : null;
    if (match == null) {
      throw FormatException('"$key": цвет в виде "#RRGGBB".');
    }
    return Color(0xFF000000 | int.parse(match.group(1)!, radix: 16));
  }

  static Color? _color(Map<String, dynamic> map, String key) =>
      map[key] == null ? null : _hex(map[key], key);

  static List<Color>? _gradient(Map<String, dynamic> map, String key) {
    final value = map[key];
    if (value == null) return null;
    if (value is! List || value.length < 2 || value.length > 4) {
      throw FormatException('"$key": список из 2–4 цветов.');
    }
    return [for (final item in value) _hex(item, key)];
  }

  static double _number(
    Map<String, dynamic> map,
    String key,
    double fallback,
    double min,
    double max,
  ) {
    final value = map[key];
    if (value == null) return fallback;
    if (value is! num) throw FormatException('"$key" должно быть числом.');
    return value.toDouble().clamp(min, max).toDouble();
  }
}
