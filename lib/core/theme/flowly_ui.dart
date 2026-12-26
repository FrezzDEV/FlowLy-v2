import 'package:flutter/material.dart';

/// The parts of the look that plugins may change. The defaults are the app's
/// own design.
class UiStyle {
  const UiStyle({
    this.accent,
    this.background = const Color(0xFF08090B),
    this.surface = const Color(0xFF17191D),
    this.navigationBar = const Color(0xFF101114),
    this.favorites = const [Color(0xFFFF5E9C), Color(0xFF8E54E9)],
    this.downloads = const [Color(0xFF2EE59D), Color(0xFF1E88E5)],
    this.fontFamily = 'Roboto',
    this.textScale = 1,
    this.homeSections = defaultSections,
    this.recentColumns = 3,
    this.tileRadius = 14,
    this.titles = const {},
  });

  static const defaultSections = [
    'recent',
    'releases',
    'popular',
    'mix',
    'history',
  ];

  /// Null keeps the accent chosen in the settings.
  final Color? accent;
  final Color background;
  final Color surface;
  final Color navigationBar;
  final List<Color> favorites;
  final List<Color> downloads;
  final String fontFamily;
  final double textScale;
  final List<String> homeSections;
  final int recentColumns;
  final double tileRadius;
  final Map<String, String> titles;
}

class FlowLyUi {
  FlowLyUi._();

  static final ValueNotifier<UiStyle> style =
      ValueNotifier<UiStyle>(const UiStyle());

  static Color get background => style.value.background;
}
