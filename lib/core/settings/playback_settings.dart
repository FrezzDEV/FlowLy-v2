import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AudioQuality {
  low('Низкое', 'До 70 кбит/с, меньше трафика'),
  medium('Среднее', 'До 128 кбит/с'),
  high('Высокое', 'Лучшее из доступных');

  const AudioQuality(this.label, this.description);
  final String label;
  final String description;
}

/// Listening preferences kept on the phone.
class PlaybackSettings extends ChangeNotifier {
  PlaybackSettings._();
  static final PlaybackSettings instance = PlaybackSettings._();

  static const MethodChannel _channel =
      MethodChannel('com.frezzdev.flowly/newpipe');
  static const _qualityKey = 'flowly.audio.quality.v1';
  static const _saverKey = 'flowly.audio.data_saver.v1';
  static const _fadeKey = 'flowly.audio.fade_seconds.v1';
  static const _autoOfflineKey = 'flowly.offline.auto.v1';
  static const _barFillKey = 'flowly.look.bar_fill.v1';

  AudioQuality _quality = AudioQuality.high;
  bool _dataSaver = false;
  int _fadeSeconds = 0;
  bool _autoOffline = false;
  bool _barFill = false;
  Future<void>? _loading;

  AudioQuality get quality => _quality;
  bool get dataSaver => _dataSaver;
  int get fadeSeconds => _fadeSeconds;
  bool get autoOffline => _autoOffline;
  bool get barFill => _barFill;

  Future<void> load() => _loading ??= _read();

  Future<void> _read() async {
    try {
      final store = await SharedPreferences.getInstance();
      final saved = store.getString(_qualityKey);
      _quality = AudioQuality.values.firstWhere(
        (item) => item.name == saved,
        orElse: () => AudioQuality.high,
      );
      _dataSaver = store.getBool(_saverKey) ?? false;
      _fadeSeconds = store.getInt(_fadeKey) ?? 0;
      _autoOffline = store.getBool(_autoOfflineKey) ?? false;
      _barFill = store.getBool(_barFillKey) ?? false;
      notifyListeners();
    } catch (_) {
      // Defaults apply until storage is available.
    }
  }

  Future<void> _save(Future<void> Function(SharedPreferences store) write) async {
    notifyListeners();
    try {
      await write(await SharedPreferences.getInstance());
    } catch (_) {
      // The choice still applies until the app closes.
    }
  }

  Future<void> setQuality(AudioQuality value) {
    _quality = value;
    return _save((store) => store.setString(_qualityKey, value.name));
  }

  Future<void> setDataSaver(bool value) {
    _dataSaver = value;
    return _save((store) => store.setBool(_saverKey, value));
  }

  Future<void> setFadeSeconds(int value) {
    _fadeSeconds = value;
    return _save((store) => store.setInt(_fadeKey, value));
  }

  Future<void> setAutoOffline(bool value) {
    _autoOffline = value;
    return _save((store) => store.setBool(_autoOfflineKey, value));
  }

  Future<void> setBarFill(bool value) {
    _barFill = value;
    return _save((store) => store.setBool(_barFillKey, value));
  }

  /// Whether the current network is mobile (or otherwise metered); null when
  /// the phone cannot tell.
  Future<bool?> isMetered() async {
    try {
      return await _channel.invokeMethod<bool>('isMetered');
    } catch (_) {
      return null;
    }
  }

  /// Saving traffic on a metered network wins over the chosen quality.
  Future<AudioQuality> streamQuality() async {
    await load();
    if (_dataSaver && await isMetered() == true) return AudioQuality.low;
    return _quality;
  }
}
