import 'package:audio_service/audio_service.dart';

import 'player_controller.dart';

late FlowLyAudioHandler flowLyAudioHandler;

/// Initialize the Android media session once, after the local player state
/// and library have been restored.
Future<void> initFlowLyAudioService() async {
  flowLyAudioHandler = await AudioService.init<FlowLyAudioHandler>(
    builder: () => FlowLyAudioHandler(PlayerController.instance),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.frezzdev.flowly.channel.audio',
      androidNotificationChannelName: 'Воспроизведение FlowLy',
      androidNotificationChannelDescription:
          'Управление текущим треком из шторки уведомлений',
      // Paused media notifications must be dismissible with a horizontal swipe.
      // While audio is active, the foreground media service keeps playback protected.
      androidNotificationOngoing: false,
      androidStopForegroundOnPause: true,
      androidShowNotificationBadge: false,
      androidNotificationIcon: 'drawable/ic_stat_flowly',
      // Обложка уходит в MediaSession и шторку: 1000px там не нужны.
      artDownscaleWidth: 512,
      artDownscaleHeight: 512,
    ),
  );
}

class FlowLyAudioHandler extends BaseAudioHandler with SeekHandler {
  FlowLyAudioHandler(this._controller) {
    _controller.addListener(_syncFromController);
    _syncFromController();
  }

  final PlayerController _controller;
  String? _lastMediaId;
  bool? _lastIsPlaying;
  bool? _lastIsFavorite;
  int _lastPositionSeconds = -1;
  int _lastDurationSeconds = -1;

  String _trackId(PlayerTrack track) =>
      track.deezerId?.toString() ?? '${track.title}|${track.artist}';

  void _syncFromController() {
    final track = _controller.currentTrack;
    if (track.title.isEmpty) {
      if (_lastMediaId != null || _lastIsPlaying != false) {
        _lastMediaId = null;
        mediaItem.add(null);
        playbackState.add(PlaybackState(
          controls: <MediaControl>[],
          processingState: AudioProcessingState.idle,
          playing: false,
        ));
        _lastIsPlaying = false;
        _lastIsFavorite = false;
        _lastPositionSeconds = 0;
        _lastDurationSeconds = 0;
      }
      return;
    }

    final id = _trackId(track);
    final duration = _controller.currentPlaybackDuration;
    final position = _controller.position;
    final playing = _controller.shouldKeepAudioServiceForeground;
    final favorite = _controller.isFavorite;

    final mediaChanged = _lastMediaId != id;
    if (mediaChanged || _lastDurationSeconds != duration.inSeconds) {
      _lastMediaId = id;
      _lastDurationSeconds = duration.inSeconds;
      final localArtwork = track.localArtworkPath;
      final artwork = track.imageUrl;
      mediaItem.add(MediaItem(
        id: id,
        title: track.title,
        artist: track.artist,
        album: track.album.isNotEmpty ? track.album : 'FlowLy',
        duration: duration > Duration.zero ? duration : null,
        artUri: localArtwork != null && localArtwork.isNotEmpty
            ? Uri.file(localArtwork)
            : artwork == null || artwork.isEmpty
                ? null
                : Uri.tryParse(artwork),
        extras: <String, dynamic>{'isFavorite': favorite},
      ));
    }

    final positionSeconds = position.inSeconds;
    final stateChanged = _lastIsPlaying != playing ||
        _lastIsFavorite != favorite ||
        (_lastPositionSeconds - positionSeconds).abs() >= 1 ||
        mediaChanged;
    if (!stateChanged) return;
    _lastIsPlaying = playing;
    _lastIsFavorite = favorite;
    _lastPositionSeconds = positionSeconds;

    playbackState.add(PlaybackState(
      controls: <MediaControl>[
        const MediaControl(
          androidIcon: 'drawable/ic_flowly_previous',
          label: 'Предыдущий трек',
          action: MediaAction.skipToPrevious,
        ),
        MediaControl(
          androidIcon: playing ? 'drawable/ic_flowly_pause' : 'drawable/ic_flowly_play',
          label: playing ? 'Пауза' : 'Воспроизвести',
          action: playing ? MediaAction.pause : MediaAction.play,
        ),
        const MediaControl(
          androidIcon: 'drawable/ic_flowly_next',
          label: 'Следующий трек',
          action: MediaAction.skipToNext,
        ),
        // audio_service не выводит custom actions в уведомление (только в
        // PlaybackState для Android 13+), поэтому «сердце» занимает слот
        // fastForward: он виден и на Android 10, и на 13+.
        MediaControl(
          androidIcon: favorite
              ? 'drawable/ic_flowly_favorite'
              : 'drawable/ic_flowly_favorite_border',
          label: favorite ? 'Убрать из избранного' : 'Нравится',
          action: MediaAction.fastForward,
        ),
      ],
      systemActions: const <MediaAction>{
        MediaAction.play,
        MediaAction.pause,
        MediaAction.playPause,
        MediaAction.skipToPrevious,
        MediaAction.skipToNext,
        MediaAction.seek,
        MediaAction.seekForward,
        MediaAction.seekBackward,
        MediaAction.stop,
      },
      androidCompactActionIndices: const <int>[0, 1, 2],
      processingState: AudioProcessingState.ready,
      playing: playing,
      updatePosition: position > duration && duration > Duration.zero
          ? duration
          : position,
      bufferedPosition: duration,
      speed: playing ? 1.0 : 0.0,
    ));
  }

  @override
  Future<void> play() async {
    if (!_controller.shouldKeepAudioServiceForeground) {
      await _controller.togglePlay();
    }
    _syncFromController();
  }

  @override
  Future<void> pause() async {
    await _controller.pausePlayback();
    _syncFromController();
  }

  @override
  Future<void> skipToNext() async {
    _controller.next();
    _syncFromController();
  }

  @override
  Future<void> skipToPrevious() async {
    _controller.previous();
    _syncFromController();
  }

  @override
  Future<void> seek(Duration position) async {
    final duration = _controller.currentPlaybackDuration;
    if (duration.inMilliseconds <= 0) return;
    _controller.seek(
      (position.inMilliseconds / duration.inMilliseconds)
          .clamp(0.0, 1.0)
          .toDouble(),
    );
    _syncFromController();
  }

  @override
  Future<void> stop() async {
    await _controller.pausePlayback();
    await super.stop();
  }

  /// Кнопка «сердце» в уведомлении (см. комментарий к controls).
  @override
  Future<void> fastForward() async {
    _controller.toggleFavorite();
    _syncFromController();
  }

  @override
  Future<void> onTaskRemoved() async {
    if (!_controller.shouldKeepAudioServiceForeground) {
      await stop();
    } else {
      await super.onTaskRemoved();
    }
  }

  void dispose() {
    _controller.removeListener(_syncFromController);
  }
}
