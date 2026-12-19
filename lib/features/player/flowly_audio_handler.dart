import 'package:audio_service/audio_service.dart';

import 'player_controller.dart';

/// Exposes FlowLy's existing player through Android's media session.
class FlowLyAudioHandler extends BaseAudioHandler {
  FlowLyAudioHandler(this._player) {
    _player.addListener(_publishState);
    _publishState();
  }

  final PlayerController _player;
  String? _publishedTrackId;
  Duration? _publishedDuration;
  Duration? _lastPublishedPosition;
  bool? _lastPublishedPlaying;
  bool? _lastPublishedFavorite;
  String? _lastPlaybackTrackId;

  void _publishState() {
    final track = _player.currentTrack;
    final trackId =
        track.deezerId?.toString() ?? '${track.title}|${track.artist}';

    if (track.title.isEmpty) {
      if (_publishedTrackId != null) {
        _publishedTrackId = null;
        mediaItem.add(null);
      }
    } else if (_publishedTrackId != trackId ||
        _publishedDuration != _player.currentPlaybackDuration) {
      _publishedTrackId = trackId;
      _publishedDuration = _player.currentPlaybackDuration;
      final artwork = track.imageUrl;
      mediaItem.add(MediaItem(
        id: trackId,
        title: track.title,
        artist: track.artist,
        album: track.album,
        duration: _player.currentPlaybackDuration,
        artUri: artwork == null || artwork.isEmpty ? null : Uri.tryParse(artwork),
      ));
    }

    final favorite = _player.isFavorite;
    final servicePlaying = _player.shouldKeepAudioServiceForeground;
    final position = _player.position;
    final positionChanged = _lastPublishedPosition == null ||
        (position - _lastPublishedPosition!).inMilliseconds.abs() >= 1000;
    final stateChanged = _lastPlaybackTrackId != trackId ||
        _lastPublishedPlaying != servicePlaying ||
        _lastPublishedFavorite != favorite;
    if (!stateChanged && !positionChanged) return;
    _lastPlaybackTrackId = trackId;
    _lastPublishedPlaying = servicePlaying;
    _lastPublishedFavorite = favorite;
    _lastPublishedPosition = position;
    playbackState.add(PlaybackState(
      controls: <MediaControl>[
        MediaControl.skipToPrevious,
        servicePlaying ? MediaControl.pause : MediaControl.play,
        MediaControl.skipToNext,
        MediaControl.custom(
          name: 'favorite',
          label: favorite ? 'Убрать из избранного' : 'В избранное',
          androidIcon: favorite
              ? 'drawable/favorite'
              : 'drawable/favorite_border',
        ),
      ],
      androidCompactActionIndices: const <int>[0, 1, 2],
      systemActions: const <MediaAction>{MediaAction.seek},
      processingState: track.title.isEmpty
          ? AudioProcessingState.idle
          : AudioProcessingState.ready,
      playing: servicePlaying,
      updatePosition: position,
      bufferedPosition: position,
      speed: 1.0,
    ));
  }

  @override
  Future<void> play() async {
    if (!_player.shouldKeepAudioServiceForeground) await _player.togglePlay();
  }

  @override
  Future<void> pause() => _player.pausePlayback();

  @override
  Future<void> skipToNext() async {
    _player.next();
  }

  @override
  Future<void> skipToPrevious() async {
    _player.previous();
  }

  @override
  Future<void> seek(Duration position) async {
    final duration = _player.currentPlaybackDuration;
    if (duration.inMilliseconds <= 0) return;
    _player.seek(
      (position.inMilliseconds / duration.inMilliseconds)
          .clamp(0.0, 1.0)
          .toDouble(),
    );
  }

  @override
  Future<dynamic> customAction(
    String name, [
    Map<String, dynamic>? extras,
  ]) async {
    if (name == 'favorite') {
      _player.toggleFavorite();
    }
    return null;
  }

  @override
  Future<void> stop() async {
    await _player.pausePlayback();
    await super.stop();
  }

  void dispose() {
    _player.removeListener(_publishState);
  }
}
