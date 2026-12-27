import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/flowly_api_service.dart';

/// Which tracks carry the "AI" mark: the ones listeners reported and the server
/// confirmed, plus the ones this listener reported.
class AiLabels extends ChangeNotifier {
  AiLabels._();
  static final instance = AiLabels._();

  static const _key = 'flowly.ai.reported.v1';

  final Set<int> _flagged = <int>{};
  final Set<int> _asked = <int>{};
  final Set<int> _waiting = <int>{};
  Timer? _batch;
  Future<void>? _restored;

  bool isAi(int? deezerId) => deezerId != null && _flagged.contains(deezerId);

  /// Asks about a shown track; several rows share one request.
  void request(int? deezerId) {
    if (deezerId == null) return;
    unawaited(_restored ??= _restore());
    if (!FlowLyApiService.instance.isConfigured || !_asked.add(deezerId)) {
      return;
    }
    _waiting.add(deezerId);
    _batch ??= Timer(const Duration(milliseconds: 400), _send);
  }

  Future<void> _send() async {
    _batch = null;
    final ids = _waiting.take(50).toList();
    _waiting.removeAll(ids);
    if (_waiting.isNotEmpty) {
      _batch = Timer(const Duration(milliseconds: 400), _send);
    }
    try {
      final found = await FlowLyApiService.instance.fetchAiFlags(ids);
      if (found.isEmpty) return;
      _flagged.addAll(found);
      notifyListeners();
    } catch (_) {
      // An older or sleeping server: ask again another time.
      _asked.removeAll(ids);
    }
  }

  Future<void> markReported(int deezerId) async {
    await (_restored ??= _restore());
    _flagged.add(deezerId);
    notifyListeners();
    final preferences = await SharedPreferences.getInstance();
    final saved = preferences.getStringList(_key) ?? const <String>[];
    await preferences.setStringList(_key, {...saved, '$deezerId'}.toList());
  }

  Future<void> _restore() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      for (final value in preferences.getStringList(_key) ?? const <String>[]) {
        final id = int.tryParse(value);
        if (id != null) _flagged.add(id);
      }
      if (_flagged.isNotEmpty) notifyListeners();
    } catch (_) {
      // The marks are optional.
    }
  }
}
