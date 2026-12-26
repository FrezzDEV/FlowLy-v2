import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/data/api/flowly_api_service.dart';
import '../player/player_controller.dart';

/// What the server says about a room.
class RoomState {
  const RoomState({
    required this.code,
    required this.isHost,
    required this.members,
    required this.track,
    required this.upcoming,
    required this.positionMs,
    required this.playing,
    required this.ageMs,
    required this.requests,
  });

  factory RoomState.fromJson(Map<String, dynamic> json) {
    List<Map<String, dynamic>> maps(dynamic raw) => [
          if (raw is List)
            for (final item in raw.whereType<Map>())
              Map<String, dynamic>.from(item),
        ];
    int number(dynamic value) => value is num ? value.toInt() : 0;
    return RoomState(
      code: '${json['code'] ?? ''}',
      isHost: json['is_host'] == true,
      members: maps(json['members']),
      track: json['track'] is Map
          ? Map<String, dynamic>.from(json['track'] as Map)
          : null,
      upcoming: maps(json['upcoming']),
      positionMs: number(json['position_ms']),
      playing: json['playing'] == true,
      ageMs: number(json['age_ms']),
      requests: maps(json['requests']),
    );
  }

  final String code;
  final bool isHost;
  final List<Map<String, dynamic>> members;
  final Map<String, dynamic>? track;
  final List<Map<String, dynamic>> upcoming;
  final int positionMs;
  final bool playing;
  final int ageMs;
  final List<Map<String, dynamic>> requests;

  /// Where the host's playback is now.
  Duration get expectedPosition =>
      Duration(milliseconds: positionMs + (playing ? ageMs : 0));
}

/// A member follows the host only when they drift noticeably.
bool needsSeek(Duration local, Duration expected) =>
    (local - expected).inMilliseconds.abs() > 3000;

/// The room this phone is in. The host publishes its playback every few
/// seconds; the others repeat it.
class RoomService extends ChangeNotifier {
  RoomService._();
  static final instance = RoomService._();

  static const _nameKey = 'flowly.room.name.v1';
  static const _interval = Duration(seconds: 3);

  RoomState? _state;
  Timer? _timer;
  bool _busy = false;
  String? _message;
  final Set<int> _accepted = <int>{};

  RoomState? get state => _state;
  bool get isInRoom => _state != null;
  bool get isGuest => _state != null && !_state!.isHost;

  /// Why the room ended or cannot be reached.
  String? get message => _message;

  Future<String> savedName() async =>
      (await SharedPreferences.getInstance()).getString(_nameKey) ?? '';

  Future<void> create(String name) => _enter(name, '', {'name': name});

  Future<void> join(String code, String name) => _enter(
        name,
        '/${Uri.encodeComponent(code.trim().toUpperCase())}/join',
        {'name': name},
      );

  Future<void> _enter(
    String name,
    String path,
    Map<String, Object?> body,
  ) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_nameKey, name);
    try {
      final json =
          await FlowLyApiService.instance.roomRequest('POST', path, body);
      _message = null;
      _accepted.clear();
      _state = RoomState.fromJson(json);
    } on FlowLyApiException catch (error) {
      throw FlowLyApiException(error.message.contains('404')
          ? path.isEmpty
              ? 'Сервер FlowLy ещё не обновлён для комнат.'
              : 'Комната с таким кодом не найдена.'
          : 'Не удалось связаться с сервером. Попробуйте ещё раз.');
    } catch (_) {
      throw const FlowLyApiException(
          'Не удалось связаться с сервером. Попробуйте ещё раз.');
    }
    _timer?.cancel();
    _timer = Timer.periodic(_interval, (_) => sync());
    notifyListeners();
    unawaited(sync());
  }

  Future<void> leave() async {
    final code = _state?.code;
    _close(null);
    if (code == null) return;
    try {
      await FlowLyApiService.instance.roomRequest('POST', '/$code/leave');
    } catch (_) {
      // The server drops silent members by itself.
    }
  }

  /// A member's suggestion for the shared queue.
  Future<bool> suggest(PlayerTrack track) async {
    final code = _state?.code;
    if (code == null) return false;
    try {
      await FlowLyApiService.instance.roomRequest('POST', '/$code/requests', {
        'track': PlayerController.instance.trackToShared(track),
      });
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> sync() async {
    final current = _state;
    if (current == null || _busy) return;
    _busy = true;
    try {
      final api = FlowLyApiService.instance;
      if (current.isHost) {
        final json = await api.roomRequest(
            'PUT', '/${current.code}/state', _hostState());
        if (_state?.code != current.code) return;
        _state = RoomState.fromJson(json);
        await _takeRequests(_state!);
      } else {
        final json = await api.roomRequest('GET', '/${current.code}');
        if (_state?.code != current.code) return;
        _state = RoomState.fromJson(json);
        await _follow(_state!);
      }
      _message = null;
      notifyListeners();
    } on FlowLyApiException catch (error) {
      if (error.message.contains('404')) {
        _close('Комната закрыта.');
      } else {
        _message = 'Нет связи с комнатой, пробуем снова.';
        notifyListeners();
      }
    } catch (_) {
      _message = 'Нет связи с комнатой, пробуем снова.';
      notifyListeners();
    } finally {
      _busy = false;
    }
  }

  void _close(String? message) {
    _timer?.cancel();
    _timer = null;
    _state = null;
    _message = message;
    notifyListeners();
  }

  Map<String, Object?> _hostState() {
    final player = PlayerController.instance;
    final track = player.currentTrack;
    final index = player.currentQueueIndex;
    return {
      'track': track.title.isEmpty ? null : player.trackToShared(track),
      'upcoming': [
        if (index >= 0)
          for (final item in player.queue.skip(index + 1).take(20))
            player.trackToShared(item),
      ],
      'position_ms': player.position.inMilliseconds,
      'playing': player.isPlaying,
      'accepted': _accepted.toList(),
    };
  }

  Future<void> _takeRequests(RoomState state) async {
    final waiting = <int>{};
    for (final request in state.requests) {
      final id = (request['id'] as num?)?.toInt();
      if (id == null) continue;
      waiting.add(id);
      if (!_accepted.add(id)) continue;
      final track =
          PlayerController.instance.trackFromShared(request['track']);
      if (track != null) await PlayerController.instance.addToQueue(track);
    }
    // The server has dropped the rest.
    _accepted.retainAll(waiting);
  }

  Future<void> _follow(RoomState state) async {
    final player = PlayerController.instance;
    final track = player.trackFromShared(state.track);
    if (track == null) return;
    final current = player.currentTrack;
    if (current.title != track.title || current.artist != track.artist) {
      if (!state.playing) {
        if (player.isPlaying) await player.togglePlay();
        return;
      }
      final queue = [
        track,
        ...state.upcoming
            .map(player.trackFromShared)
            .whereType<PlayerTrack>(),
      ];
      unawaited(player.playTrack(track, queue: queue));
      return;
    }
    if (player.isResolvingTrack) return;
    if (state.playing != player.isPlaying) await player.togglePlay();
    if (state.playing &&
        needsSeek(player.position, state.expectedPosition)) {
      player.seekTo(state.expectedPosition);
    }
  }
}
