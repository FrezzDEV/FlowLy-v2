import 'dart:io';

import 'package:flowly/core/theme/flowly_ui.dart';
import 'package:flowly/features/plugins/plugin_store.dart';
import 'package:flowly/features/plugins/plugins_screen.dart';
import 'package:flowly/features/plugins/ui_plugin.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('the example and the shipped plugins install', () {
    final sources = [
      examplePlugin,
      for (final file in Directory('examples/plugins').listSync())
        File(file.path).readAsStringSync(),
    ];
    expect(sources.length, 3);
    for (final source in sources) {
      UiPlugin.parse(source);
    }
  });

  test('mistakes are refused', () {
    for (final source in [
      'not json',
      '{"id": "a1", "name": "x"}',
      '{"flowlyPlugin": 1, "id": "Bad Id", "name": "x"}',
      '{"flowlyPlugin": 1, "id": "a1", "name": "x", '
          '"colors": {"background": "#FFFFFF"}}',
      '{"flowlyPlugin": 1, "id": "a1", "name": "x", '
          '"home": {"sections": ["ads"]}}',
      '{"flowlyPlugin": 1, "id": "a1", "name": "x", '
          '"text": {"font": "Comic"}}',
    ]) {
      expect(() => UiPlugin.parse(source), throwsFormatException,
          reason: source);
    }
  });

  test('enabled plugins change the style and can be turned off', () async {
    final store = PluginStore.instance;
    addTearDown(() => store.remove('a1'));
    await store.install(
      '{"flowlyPlugin": 1, "id": "a1", "name": "x", '
      '"colors": {"accent": "#FF0000"}, "text": {"scale": 9}, '
      '"home": {"sections": ["recent"]}}',
    );
    var style = FlowLyUi.style.value;
    expect(style.accent, const Color(0xFFFF0000));
    expect(style.textScale, 1.3);
    expect(style.homeSections, ['recent']);

    await store.setEnabled('a1', false);
    style = FlowLyUi.style.value;
    expect(style.accent, isNull);
    expect(style.homeSections, UiStyle.defaultSections);
  });
}
