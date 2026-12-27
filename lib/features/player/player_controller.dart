import 'package:flutter/services.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'package:flutter/material.dart';
import '../../core/data/lyrics/lrclib_service.dart';
import '../../core/data/metadata/cover_url.dart';
import '../../core/settings/playback_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:just_audio/just_audio.dart';

import '../../core/data/deezer/deezer_service.dart';
import '../../core/data/api/flowly_api_service.dart';
import '../../core/data/newpipe/newpipe_stream_service.dart';
import '../../core/data/lastfm/lastfm_service.dart';
import '../../core/data/providers/audius/audius_provider.dart';
import '../../core/data/providers/common/stream_provider.dart';
import '../library/backup.dart';
import '../profile/listening_stats.dart';
import '../library/playlist_import.dart';
import 'fade.dart';
import 'favorite_artists.dart';
import 'radio_queue.dart';
import 'stream_resolver.dart';

/// Controls FlowLy playback, the active queue, and the local music library.
class PlayerTrack {
  const PlayerTrack({
    required this.title,
    required this.artist,
    required this.color,
    required this.icon,
    required this.duration,
    this.album = 'Single',
    this.imageUrl,
    this.deezerId,
    this.videoId,
    this.previewUrl,
    this.deezerLink,
    this.artistImageUrl,
    this.deezerArtistId,
    this.deezerAlbumId,
    this.albumTrackCount,
    this.localAudioPath,
    this.localArtworkPath,
    this.recommendationAffinity = 0,
  });

  final String title;
  final String artist;
  final Color color;
  final IconData icon;
  final Duration duration;
  final String album;
  final String? imageUrl;
  final int? deezerId;

  /// The exact YouTube upload of a track imported from YouTube Music.
  final String? videoId;
  final String? previewUrl;
  final String? deezerLink;
  final String? artistImageUrl;
  final int? deezerArtistId;
  final int? deezerAlbumId;
  final int? albumTrackCount;
  final String? localAudioPath;
  final String? localArtworkPath;
  /// Relative similarity confidence assigned to a candidate source (0..1).
  final double recommendationAffinity;

  PlayerTrack copyWith({String? videoId, String? localAudioPath, bool clearLocalAudioPath = false, String? localArtworkPath, bool clearLocalArtworkPath = false}) => PlayerTrack(
    title: title, artist: artist, color: color, icon: icon, duration: duration,
    album: album, imageUrl: imageUrl, deezerId: deezerId, videoId: videoId ?? this.videoId, previewUrl: previewUrl,
    deezerLink: deezerLink, artistImageUrl: artistImageUrl, deezerArtistId: deezerArtistId,
    deezerAlbumId: deezerAlbumId, albumTrackCount: albumTrackCount,
    localAudioPath: clearLocalAudioPath ? null : (localAudioPath ?? this.localAudioPath),
    localArtworkPath: clearLocalArtworkPath ? null : (localArtworkPath ?? this.localArtworkPath),
    recommendationAffinity: recommendationAffinity,
  );

  // Deezer preview URLs are metadata only. Playback duration always
  // reflects the complete catalog track, never the 30-second preview limit.
  Duration get playbackDuration => duration;
}

String? _largeCover(String? url) => url == null ? null : highResCover(url);

class MusicPlaylist {
  MusicPlaylist({
    required this.id,
    required this.name,
    Iterable<PlayerTrack> tracks = const <PlayerTrack>[],
    this.isSystem = false,
    this.coverPath,
    this.isBookmarked = false,
  }) : tracks = List<PlayerTrack>.unmodifiable(tracks);

  final String id;
  final String name;
  final List<PlayerTrack> tracks;
  final bool isSystem;
  final String? coverPath;
  final bool isBookmarked;

  MusicPlaylist copyWith({
    String? name,
    Iterable<PlayerTrack>? tracks,
    String? coverPath,
    bool clearCoverPath = false,
    bool? isBookmarked,
  }) =>
      MusicPlaylist(
        id: id,
        name: name ?? this.name,
        tracks: tracks ?? this.tracks,
        isSystem: isSystem,
        coverPath: clearCoverPath ? null : (coverPath ?? this.coverPath),
        isBookmarked: isBookmarked ?? this.isBookmarked,
      );
}

/// In-app recommendation ranking. It requires no API key, remote ranking
/// service, or server-side user profile. External catalogs only expand candidates.
class MusicRecommendationEngine {
  static const Set<String> _ignoredTokens = {
    'feat', 'ft', 'official', 'audio', 'video', 'lyrics', 'remix', 'artist',
    'version', 'prod', 'single', 'album', 'the', 'and', 'with',
  };

  static String _normalize(String value) => value
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-zа-яёіїєґ0-9]+', caseSensitive: false), ' ')
      .trim();

  static Set<String> _tokens(String value) => _normalize(value)
      .split(RegExp(r'\s+'))
      .where((token) => token.length > 1 && !_ignoredTokens.contains(token))
      .toSet();

  static double _overlap(String first, String second) {
    final a = _tokens(first);
    final b = _tokens(second);
    if (a.isEmpty || b.isEmpty) return 0;
    final intersection = a.intersection(b).length;
    final union = a.union(b).length;
    return union == 0 ? 0.0 : intersection / union;
  }

  // Use title + artist even when only one copy has a provider ID. This
  // prevents imported/local tracks from reappearing as "new" recommendations.
  static String _identity(PlayerTrack track) =>
      'text:${_normalize(track.title)}|${_normalize(track.artist)}';

  static List<PlayerTrack> recommend({
    required Iterable<PlayerTrack> history,
    required Iterable<PlayerTrack> favorites,
    required Iterable<PlayerTrack> candidates,
    Iterable<String> favoriteArtistNames = const <String>[],
    int limit = 24,
  }) {
    if (limit <= 0) return const <PlayerTrack>[];
    final historyList = history.toList(growable: false);
    final favoriteList = favorites.toList(growable: false);
    final preferredArtists = favoriteArtistNames
        .map(_normalize)
        .where((name) => name.isNotEmpty)
        .toSet();
    final heard = <String>{
      ...historyList.map(_identity),
      ...favoriteList.map(_identity),
    };
    final seeds = <({PlayerTrack track, double weight})>[];
    for (var i = 0; i < historyList.length && i < 20; i++) {
      seeds.add((track: historyList[i], weight: 1 / (1 + i * .16)));
    }
    for (final favorite in favoriteList) {
      seeds.add((track: favorite, weight: 1.35));
    }

    // No listening signal means there is no defensible personal recommendation.
    // Do not disguise a generic global chart as a personalized feed.
    if (seeds.isEmpty && preferredArtists.isEmpty) {
      return const <PlayerTrack>[];
    }

    final scored = <({PlayerTrack track, double score})>[];
    final seen = <String>{};
    for (final candidate in candidates) {
      final identity = _identity(candidate);
      if (!seen.add(identity) || heard.contains(identity)) continue;
      var score = candidate.recommendationAffinity * 3.2;
      if (preferredArtists
          .any((preferred) => creditsArtist(candidate.artist, preferred))) {
        score += 7.0;
      }
      for (final seed in seeds) {
        final source = seed.track;
        final weight = seed.weight;
        if (_normalize(candidate.artist) == _normalize(source.artist)) {
          score += 5.0 * weight;
        }
        // "Single" is the placeholder for a missing album, not a shared one.
        final album = _normalize(candidate.album);
        if (album.isNotEmpty &&
            album != 'single' &&
            album == _normalize(source.album)) {
          score += 2.2 * weight;
        }
        score += _overlap(candidate.artist, source.artist) * 2.0 * weight;
        score += _overlap(candidate.title, source.title) * 1.1 * weight;
        if (candidate.duration.inSeconds > 0 &&
            source.duration.inSeconds > 0) {
          final delta = (candidate.duration.inSeconds -
                  source.duration.inSeconds)
              .abs();
          score += (1 - (delta / 180).clamp(0.0, 1.0).toDouble()) *
              .25 * weight;
        }
      }
      // Duration is only a tie-breaker; it must not recommend unrelated
      // songs by itself. Require a meaningful artist, album, title, or
      // candidate-source similarity signal.
      if (score >= .35) {
        scored.add((track: candidate, score: score));
      }
    }

    // Re-rank for artist diversity without discarding strong seed affinity.
    final remaining = [...scored];
    final result = <PlayerTrack>[];
    final artistCounts = <String, int>{};
    while (remaining.isNotEmpty && result.length < limit) {
      var bestIndex = 0;
      var bestScore = double.negativeInfinity;
      for (var i = 0; i < remaining.length; i++) {
        final item = remaining[i];
        final artist = _normalize(item.track.artist);
        final adjusted = item.score - (artistCounts[artist] ?? 0) * 1.15;
        if (adjusted > bestScore) {
          bestScore = adjusted;
          bestIndex = i;
        }
      }
      final selected = remaining.removeAt(bestIndex).track;
      result.add(selected);
      final artist = _normalize(selected.artist);
      artistCounts[artist] = (artistCounts[artist] ?? 0) + 1;
    }
    return List<PlayerTrack>.unmodifiable(result);
  }
}

enum PlaybackRepeatMode { off, one, all }

class PlayerController extends ChangeNotifier {
  static final PlayerController instance = PlayerController._();

  static const String favoritesPlaylistId = 'system_favorites';
  static const String downloadsPlaylistId = 'system_downloads';
  static const String offlinePlaylistId = 'system_offline';
  static const String _offlineName = 'Офлайн-рекомендации';
  static const String _playlistStorageKey = 'flowly.playlists.v1';
  static const String _recentSearchesKey = 'flowly.search.history.v1';
  static const String _recentSearchTracksKey = 'flowly.search.tracks.v1';
  static const String _recentSearchArtistsKey = 'flowly.search.artists.v1';
  static const String _favoriteArtistsKey = 'flowly.favorite.artists.v1';
  static const String _artistPoolKey = 'flowly.favorite.artists.pool.v1';
  static const String _excludedTagsKey = 'flowly.excluded.tags.v1';
  static const String _dislikedKey = 'flowly.disliked.tracks.v1';
  static const int _maxSkips = 15;
  static const String _recentlyPlayedKey = 'flowly.recently.played.v1';
  static const String _playCountsKey = 'flowly.play.counts.v1';
  static const String _recommendationCandidatesKey =
      'flowly.recommendation.candidates.v1';

  // Real catalog entries are loaded from Deezer. No fabricated demo tracks.
  static List<PlayerTrack> catalog = <PlayerTrack>[];

  PlayerTrack _currentTrack = const PlayerTrack(
    title: '',
    artist: '',
    album: '',
    color: Color(0xFF252830),
    icon: Icons.music_note_rounded,
    duration: Duration.zero,
  );
  bool _isPlaying = false;
  bool _isResolvingTrack = false;
  double _progress = 0;
  bool _initialized = false;
  bool _hasAudioSource = false;
  bool _isFullTrackSource = false;
  int _audioRequest = 0;
  Future<void> _sourceChangeQueue = Future<void>.value();
  int _lastProgressNotificationMs = 0;
  String? _playbackError;
  final AudioPlayer _audioPlayer = AudioPlayer();
  final ValueNotifier<int> searchHistoryRevision = ValueNotifier<int>(0);
  final Map<String, http.Client> _activeDownloads = <String, http.Client>{};
  final List<String> _recentSearchQueries = <String>[];
  final List<PlayerTrack> _recentSearchTracks = <PlayerTrack>[];
  final List<Map<String, dynamic>> _recentSearchedArtists = <Map<String, dynamic>>[];
  final List<String> _favoriteArtists = <String>[];
  final FavoriteArtistPool _artistPool = FavoriteArtistPool();
  final Set<String> _excludedTags = <String>{};
  final Set<String> _disliked = <String>{};

  /// Tried after YouTube, in this order.
  final List<StreamProvider> _backupProviders = <StreamProvider>[
    AudiusProvider(),
  ];

  /// Tracks no source could play, for the current queue only.
  final Set<String> _unavailable = <String>{};
  final List<PlayerTrack> _recentlyPlayed = <PlayerTrack>[];
  final Map<String, int> _playCounts = <String, int>{};
  List<PlayerTrack> _globalPopularTracks = <PlayerTrack>[];
  final List<PlayerTrack> _recommendationCandidates = <PlayerTrack>[];
  List<PlayerTrack> _recommendations = <PlayerTrack>[];
  List<PlayerTrack> _playQueue = <PlayerTrack>[];
  final List<PlayerTrack> _previousTracks = <PlayerTrack>[];
  bool _completionHandled = false;
  /// The user intent an end-of-queue wait is already running for.
  int _waitingIntent = -1;
  /// Changes when the user picks a track or pauses, so a pending automatic
  /// transition never overrides what the user did.
  int _userIntent = 0;
  /// Changes when a new queue replaces the old one.
  int _queueGeneration = 0;
  int _refillGeneration = -1;
  Future<void>? _refill;
  Completer<void>? _queueGrew;
  final List<PlayerTrack> _replayPool = <PlayerTrack>[];
  /// Album or playlist the queue was started from; repeat-all restarts it.
  List<PlayerTrack>? _queueContext;
  /// Position in the history where the current queue began.
  int _cycleStart = 0;
  static const int _minUpcoming = 3;
  static const int _enoughUpcoming = 5;
  static const int _instantCount = 6;

  /// Tracks queued from local data until the radio answers.
  final Set<String> _provisional = <String>{};

  /// Queued by hand: they keep their place ahead of the radio.
  final Set<String> _manual = <String>{};

  /// Removed by hand: the radio must not bring them back to this queue.
  final Set<String> _dismissed = <String>{};

  /// Test seams: replace the network sources, audio start and retry pause.
  @visibleForTesting
  RadioSources Function(PlayerTrack seed)? debugRadioSources;
  /// Returns the stream error for the track, or null when it starts.
  @visibleForTesting
  Future<String?> Function(PlayerTrack track)? debugStartPlayback;
  @visibleForTesting
  ArtistCatalogLoader? debugArtistLoader;
  @visibleForTesting
  List<PlayerTrack>? debugInstantTracks;
  @visibleForTesting
  Duration retryDelay = const Duration(seconds: 2);
  PlaybackRepeatMode _repeatMode = PlaybackRepeatMode.off;
  int _recommendationRefreshGeneration = 0;
  bool _refreshingStream = false;
  DateTime? _streamResolvedAt;
  final Map<String, ({String path, DateTime cachedAt})> _prefetchedAudioFiles =
      <String, ({String path, DateTime cachedAt})>{};
  final Set<String> _prefetchingTracks = <String>{};
  List<LastFmTag> _currentTrackTags = const <LastFmTag>[];
  List<LastFmTrack> _lastFmSimilarTracks = const <LastFmTrack>[];

  List<LastFmTag> get currentTrackTags => List.unmodifiable(_currentTrackTags);
  List<LastFmTrack> get lastFmSimilarTracks => List.unmodifiable(_lastFmSimilarTracks);

  /// Ranked locally from listening history and cached candidate metadata.
  /// The playback queue remains separate from the recommendation feed.
  List<PlayerTrack> get recommendations =>
      List<PlayerTrack>.unmodifiable(_recommendations);

  bool playlistContains(MusicPlaylist playlist, PlayerTrack track) =>
      playlist.tracks.any((item) => _sameTrack(item, track));

  bool isTrackFavorite(PlayerTrack track) =>
      playlistById(favoritesPlaylistId)?.tracks.any(
        (item) => _sameTrack(item, track),
      ) ?? false;

  PlayerController._() {
    unawaited(PlaybackSettings.instance.load());
    // Widget tests must not leave timers behind.
    if (!Platform.environment.containsKey('FLUTTER_TEST')) {
      Timer(const Duration(seconds: 45), topUpOffline);
      Timer.periodic(const Duration(minutes: 30), (_) => topUpOffline());
    }
    _audioPlayer.playerStateStream.listen((state) {
      final playbackStarted = state.playing && !_isPlaying;
      if (playbackStarted) _recordGlobalPlay(_currentTrack);
      if (state.playing) _isResolvingTrack = false;
      _isPlaying = state.playing;
      if (state.processingState != ProcessingState.completed) {
        _completionHandled = false;
      } else {
        // Keep the media service active while immediately advancing the queue.
        _isPlaying = false;
        _progress = 1;
        if (!_completionHandled) {
          _completionHandled = true;
          _onSourceCompleted();
        }
      }
      notifyListeners();
    });
    _audioPlayer.positionStream.listen((position) {
      if (!_hasAudioSource) {
        _progress = 0;
        return;
      }
      _applyFade(position);
      _countListening(position);
      final duration = currentPlaybackDuration;
      if (duration.inMilliseconds > 0) {
        _progress = (position.inMilliseconds / duration.inMilliseconds)
            .clamp(0.0, 1.0).toDouble();
        final now = DateTime.now().millisecondsSinceEpoch;
        if (now - _lastProgressNotificationMs >= 1000) {
          _lastProgressNotificationMs = now;
          notifyListeners();
        }
      }
    });
    _audioPlayer.playbackEventStream.listen(
      (_) {},
      onError: (Object error, StackTrace stackTrace) {
        unawaited(_refreshStreamAfterError());
      },
    );
  }
  List<MusicPlaylist> _playlists = [
    MusicPlaylist(id: favoritesPlaylistId, name: 'Избранное', isSystem: true),
    MusicPlaylist(id: downloadsPlaylistId, name: 'Скачанные', isSystem: true),
    MusicPlaylist(id: offlinePlaylistId, name: _offlineName, isSystem: true),
  ];

  void _onSourceCompleted() {
    final completedTrack = _currentTrack;
    final completedDuration = currentPlaybackDuration.inMilliseconds;
    if (completedTrack.deezerId != null) {
      unawaited(FlowLyApiService.instance.recordEvent(
        deezerId: completedTrack.deezerId!,
        eventType: 'complete',
        playedMs: completedDuration,
        durationMs: completedTrack.duration.inMilliseconds,
      ));
    }
    if (_sleepAfterTrack) {
      _sleepAfterTrack = false;
      unawaited(_audioPlayer.pause());
      unawaited(_audioPlayer.seek(Duration.zero));
      _progress = 0;
      return;
    }
    _isResolvingTrack = true;
    if (_repeatMode == PlaybackRepeatMode.one) {
      Future<void>.microtask(_restartCurrent);
    } else {
      Future<void>.microtask(handleTrackCompleted);
    }
  }

  double _volume = 1;

  void _applyFade(Duration position) {
    final volume = fadeVolume(
      position,
      _audioPlayer.duration,
      _repeatMode == PlaybackRepeatMode.one
          ? Duration.zero
          : Duration(seconds: PlaybackSettings.instance.fadeSeconds),
    );
    if ((volume - _volume).abs() < 0.02 && !(volume == 1 && _volume != 1)) {
      return;
    }
    _volume = volume;
    unawaited(_audioPlayer.setVolume(volume));
  }

  Timer? _sleepTimer;
  DateTime? _sleepAt;
  bool _sleepAfterTrack = false;

  bool get sleepAfterTrack => _sleepAfterTrack;
  bool get hasSleepTimer => _sleepAfterTrack || _sleepAt != null;
  Duration? get sleepRemaining => _sleepAt?.difference(DateTime.now());

  void setSleepTimer(Duration after) {
    cancelSleepTimer();
    _sleepAt = DateTime.now().add(after);
    _sleepTimer = Timer(after, () {
      _sleepAt = null;
      unawaited(pausePlayback());
      notifyListeners();
    });
    notifyListeners();
  }

  void sleepAfterCurrent() {
    cancelSleepTimer();
    _sleepAfterTrack = true;
    notifyListeners();
  }

  void cancelSleepTimer() {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepAt = null;
    _sleepAfterTrack = false;
    notifyListeners();
  }

  bool _shuffled = false;
  List<PlayerTrack> _orderBeforeShuffle = const <PlayerTrack>[];

  bool get isShuffled => _shuffled;

  /// Mixes what is still to play; turning it off restores the order.
  void toggleShuffle() {
    _shuffled = !_shuffled;
    final start = currentQueueIndex + 1;
    final upcoming = _playQueue.sublist(start);
    if (_shuffled) {
      _orderBeforeShuffle = List<PlayerTrack>.of(upcoming);
      upcoming.shuffle();
    } else {
      final restored = [
        for (final track in _orderBeforeShuffle)
          if (upcoming.any((item) => _sameTrack(item, track))) track,
      ];
      final added = upcoming.where(
        (item) => !restored.any((track) => _sameTrack(item, track)),
      );
      upcoming
        ..clear()
        ..addAll([...restored, ...added]);
    }
    _playQueue = [..._playQueue.sublist(0, start), ...upcoming];
    notifyListeners();
  }

  @visibleForTesting
  set debugQueue(List<PlayerTrack> tracks) {
    _playQueue = List<PlayerTrack>.of(tracks);
    _shuffled = false;
  }

  Future<void> _restartCurrent() async {
    try {
      await _audioPlayer.seek(Duration.zero);
      _progress = 0;
      await _audioPlayer.play();
    } catch (error) {
      _playbackError = error.toString();
      _isResolvingTrack = false;
      notifyListeners();
    }
  }

  /// Automatic transition after the current track ends.
  @visibleForTesting
  Future<void> handleTrackCompleted() => _playNextFromQueue(automatic: true);

  PlayerTrack get currentTrack => _currentTrack;
  PlaybackRepeatMode get repeatMode => _repeatMode;
  List<PlayerTrack> get queue => List<PlayerTrack>.unmodifiable(_playQueue);
  int get currentQueueIndex => _playQueue.indexWhere((item) => _sameTrack(item, _currentTrack));

  /// Puts the track right after the current one.
  Future<void> playNext(PlayerTrack track) => _enqueue(track, first: true);

  /// Puts the track after the ones already queued by hand, before the radio.
  Future<void> addToQueue(PlayerTrack track) => _enqueue(track, first: false);

  Future<void> _enqueue(PlayerTrack track, {required bool first}) async {
    if (_currentTrack.title.isEmpty) return playTrack(track);
    if (_sameTrack(track, _currentTrack)) return;
    _unavailable.remove(trackTextKey(track));
    _dismissed.remove(trackTextKey(track));
    final queue = [
      for (final item in _playQueue)
        if (!_sameTrack(item, track)) item,
    ];
    var at = queue.indexWhere((item) => _sameTrack(item, _currentTrack));
    if (at < 0) {
      queue.insert(0, _currentTrack);
      at = 0;
    }
    at++;
    if (!first) {
      while (at < queue.length && _manual.contains(trackTextKey(queue[at]))) {
        at++;
      }
    }
    queue.insert(at, track);
    _manual.add(trackTextKey(track));
    _commitQueue(queue);
  }

  /// Drag and drop among the upcoming tracks, with the indexes of
  /// `ReorderableListView.onReorder`.
  void moveInQueue(int oldIndex, int newIndex) {
    final current = currentQueueIndex;
    if (oldIndex <= current || oldIndex >= _playQueue.length) return;
    if (newIndex > oldIndex) newIndex--;
    final target = newIndex.clamp(current + 1, _playQueue.length - 1).toInt();
    if (target == oldIndex) return;
    final queue = List<PlayerTrack>.of(_playQueue);
    queue.insert(target, queue.removeAt(oldIndex));
    _commitQueue(queue);
  }

  void removeFromQueue(PlayerTrack track) {
    if (_sameTrack(track, _currentTrack)) return;
    _dismissed.add(trackTextKey(track));
    _manual.remove(trackTextKey(track));
    _replayPool.removeWhere((item) => _sameTrack(item, track));
    _commitQueue([
      for (final item in _playQueue)
        if (!_sameTrack(item, track)) item,
    ]);
    _ensureUpcoming();
  }

  void _commitQueue(List<PlayerTrack> queue) {
    _playQueue = queue;
    // What the listener arranged is no longer a stand-in to be replaced.
    _provisional.clear();
    notifyListeners();
    unawaited(_prefetchNextTrack());
  }

  void cycleRepeatMode() {
    _repeatMode = switch (_repeatMode) {
      PlaybackRepeatMode.off => PlaybackRepeatMode.one,
      PlaybackRepeatMode.one => PlaybackRepeatMode.all,
      PlaybackRepeatMode.all => PlaybackRepeatMode.off,
    };
    notifyListeners();
  }

  Future<void> playQueuedTrack(PlayerTrack track) =>
      _playTrack(track, preserveQueue: true);

  /// Tracks ranked by plays recorded by this FlowLy installation.
  List<PlayerTrack> get popularTracks {
    if (FlowLyApiService.instance.isConfigured) {
      return List<PlayerTrack>.unmodifiable(_globalPopularTracks);
    }
    final known = <String, PlayerTrack>{};
    for (final track in [...catalog, ..._recentlyPlayed,
      ...(playlistById(favoritesPlaylistId)?.tracks ?? const <PlayerTrack>[])]) {
      known.putIfAbsent(_trackKey(track), () => track);
    }
    final ranked = known.entries
        .where((entry) => (_playCounts[entry.key] ?? 0) > 0)
        .toList()
      ..sort((a, b) {
        final byPlays = (_playCounts[b.key] ?? 0).compareTo(_playCounts[a.key] ?? 0);
        return byPlays != 0 ? byPlays : a.value.title.compareTo(b.value.title);
      });
    return List<PlayerTrack>.unmodifiable(ranked.take(8).map((entry) => entry.value));
  }

  String _trackKey(PlayerTrack track) => track.deezerId?.toString() ??
      '${track.title.toLowerCase()}|${track.artist.toLowerCase()}';
  bool get isPlaying => _isPlaying;
  bool get shouldKeepAudioServiceForeground => _isPlaying || _isResolvingTrack;
  bool get isFavorite => playlistById(favoritesPlaylistId)?.tracks.any(
        (track) => _sameTrack(track, _currentTrack),
      ) ?? false;
  double get progress => _progress;
  Duration get currentPlaybackDuration =>
      _hasAudioSource && _audioPlayer.duration != null
          ? _audioPlayer.duration!
          : _currentTrack.duration;
  String? get playbackError => _playbackError;
  List<MusicPlaylist> get playlists =>
      List<MusicPlaylist>.unmodifiable(_playlists);

  bool isPlaylistBookmarked(String playlistId) =>
      playlistById(playlistId)?.isBookmarked ?? false;

  Future<void> togglePlaylistBookmark(String playlistId) async {
    final index = _playlists.indexWhere((playlist) => playlist.id == playlistId);
    if (index < 0 || _playlists[index].isSystem) return;
    final updated = [..._playlists];
    updated[index] = updated[index].copyWith(
      isBookmarked: !updated[index].isBookmarked,
    );
    _playlists = updated;
    notifyListeners();
    await _persistPlaylists();
  }
  List<String> get recentSearchQueries =>
      List<String>.unmodifiable(_recentSearchQueries);
  List<PlayerTrack> get recentSearchTracks =>
      List<PlayerTrack>.unmodifiable(_recentSearchTracks);
  List<Map<String, dynamic>> get recentSearchedArtists =>
      List<Map<String, dynamic>>.unmodifiable(_recentSearchedArtists);
  List<String> get favoriteArtists => List<String>.unmodifiable(_favoriteArtists);

  bool isArtistFavorite(String name) => _favoriteArtists.any(
        (item) => item.toLowerCase() == name.trim().toLowerCase(),
      );

  Future<void> setFavoriteArtists(Iterable<String> artists) async {
    final seen = <String>{};
    final updated = <String>[];
    for (final raw in artists) {
      final name = raw.trim();
      if (name.isNotEmpty && seen.add(name.toLowerCase()) && updated.length < 50) {
        updated.add(name);
      }
    }
    _favoriteArtists
      ..clear()
      ..addAll(updated);
    _artistPool.select(_favoriteArtists);
    _refreshRecommendations();
    notifyListeners();
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setStringList(_favoriteArtistsKey, _favoriteArtists);
    } catch (_) {
      // Keep the selection for the current session if storage is unavailable.
    }
    unawaited(_refreshArtistPool());
  }

  Set<String> get excludedTags => Set<String>.unmodifiable(_excludedTags);

  /// "Do not recommend" categories, also applied to sources on the phone.
  Future<void> setExcludedTags(Iterable<String> tags) async {
    _excludedTags
      ..clear()
      ..addAll(tags);
    _refreshRecommendations();
    notifyListeners();
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setStringList(_excludedTagsKey, _excludedTags.toList());
    } catch (_) {}
  }

  bool _isRecommendable(PlayerTrack track) {
    final key = trackTextKey(track);
    return !_disliked.contains(key) &&
        !_unavailable.contains(key) &&
        !isExcludedVersion(track, _excludedTags);
  }

  Future<void> _refreshArtistPool() async {
    var changed = false;
    await _artistPool.refresh(
      debugArtistLoader ?? _loadArtistCatalog,
      onChanged: () {
        changed = true;
        _refreshRecommendations();
        notifyListeners();
      },
    );
    if (!changed) return;
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString(
        _artistPoolKey,
        jsonEncode([
          for (final item in _artistPool.catalogs)
            {
              'name': item.name,
              'id': item.artistId,
              'at': item.fetchedAt.millisecondsSinceEpoch,
              'tracks': item.tracks.map(_trackToJson).toList(),
              'related': item.related.map(_trackToJson).toList(),
            },
        ]),
      );
    } catch (_) {
      // The pool is rebuilt on the next start.
    }
  }

  List<ArtistCatalog> _readStoredPool(String? encoded) {
    if (encoded == null || encoded.isEmpty) return const <ArtistCatalog>[];
    try {
      return [
        for (final item in (jsonDecode(encoded) as List).whereType<Map>())
          ArtistCatalog(
            name: item['name'].toString(),
            artistId: (item['id'] as num?)?.toInt(),
            fetchedAt: DateTime.fromMillisecondsSinceEpoch(
                (item['at'] as num).toInt()),
            tracks: _readStoredTracks(jsonEncode(item['tracks'])),
            related: _readStoredTracks(jsonEncode(item['related'])),
          ),
      ];
    } catch (_) {
      return const <ArtistCatalog>[];
    }
  }

  /// Songs of one favorite: from the FlowLy search and, from the phone, the
  /// Deezer top plus a few similar artists. Either source may fail.
  Future<ArtistCatalog> _loadArtistCatalog(String name) async {
    const timeout = Duration(seconds: 15);

    Future<List<PlayerTrack>> fromApi() async {
      if (!FlowLyApiService.instance.isConfigured) return const [];
      try {
        final rows = await FlowLyApiService.instance
            .searchTracks(name)
            .timeout(timeout);
        return rows
            .map(_fromApiTrack)
            .whereType<PlayerTrack>()
            .where((track) => creditsArtist(track.artist, name))
            .toList();
      } catch (_) {
        return const [];
      }
    }

    Future<List<PlayerTrack>> top(int artistId, int limit) async {
      try {
        final rows = await DeezerService.instance
            .fetchArtistTracks(artistId, limit: limit)
            .timeout(timeout);
        return rows.map(_fromDeezer).toList();
      } catch (_) {
        return const [];
      }
    }

    int? artistId;
    Future<({List<PlayerTrack> own, List<PlayerTrack> related})>
        fromDeezer() async {
      try {
        final found = await DeezerService.instance
            .searchArtists(name, limit: 10)
            .timeout(timeout);
        for (final item in found) {
          if (item['id'] is num &&
              normalizeTrackText((item['name'] ?? '').toString()) ==
                  normalizeTrackText(name)) {
            artistId = (item['id'] as num).toInt();
            break;
          }
        }
        final id = artistId;
        if (id == null) return (own: <PlayerTrack>[], related: <PlayerTrack>[]);
        final own = top(id, 15);
        final similar = await DeezerService.instance
            .fetchRelatedArtists(id, limit: 3)
            .timeout(timeout)
            .catchError((Object _) => <Map<String, dynamic>>[]);
        final related = await Future.wait([
          for (final item in similar)
            if (item['id'] is num) top((item['id'] as num).toInt(), 5),
        ]);
        return (own: await own, related: interleaveTracks(related));
      } catch (_) {
        return (own: <PlayerTrack>[], related: <PlayerTrack>[]);
      }
    }

    final api = fromApi();
    final deezer = await fromDeezer();
    return ArtistCatalog(
      name: name,
      artistId: artistId,
      fetchedAt: DateTime.now(),
      tracks: uniqueTracks(interleaveTracks([await api, deezer.own]))
          .take(10)
          .toList(),
      related: deezer.related,
    );
  }

  Future<void> recordSearchedArtist(Map<String, dynamic> artist) async {
    final name = (artist['name'] ?? '').toString().trim();
    if (name.isEmpty) return;
    final rawId = artist['id'];
    final id = rawId is num ? rawId.toInt() : int.tryParse('$rawId');
    final picture = (artist['picture_xl'] ??
            artist['picture_big'] ??
            artist['picture_medium'] ??
            artist['picture'] ??
            '').toString();
    final entry = <String, dynamic>{
      if (id != null) 'id': id,
      'name': name,
      'picture': picture,
    };
    _recentSearchedArtists.removeWhere((item) {
      final itemId = item['id'];
      if (id != null && itemId is num) return itemId.toInt() == id;
      return (item['name'] ?? '').toString().toLowerCase() == name.toLowerCase();
    });
    _recentSearchedArtists.insert(0, entry);
    if (_recentSearchedArtists.length > 20) _recentSearchedArtists.removeLast();
    searchHistoryRevision.value++;
    notifyListeners();
    await _persistHistory();
  }

  Future<void> removeSearchedArtist(Map<String, dynamic> artist) async {
    final id = artist['id'];
    final name = (artist['name'] ?? '').toString().toLowerCase();
    _recentSearchedArtists.removeWhere((item) {
      final itemId = item['id'];
      if (id is num && itemId is num) return itemId.toInt() == id.toInt();
      return (item['name'] ?? '').toString().toLowerCase() == name;
    });
    searchHistoryRevision.value++;
    notifyListeners();
    await _persistHistory();
  }
  List<PlayerTrack> get recentlyPlayed =>
      List<PlayerTrack>.unmodifiable(_recentlyPlayed);

  // Compatibility with the player widget; timing comes from just_audio.
  void setExternalPlaybackClock(bool enabled) {}
  void setExternalProgress(double value) => seek(value);

  Future<void> recordSearchQuery(String query) async {
    final clean = query.trim();
    if (clean.isEmpty) return;
    _recentSearchQueries.removeWhere(
      (item) => item.toLowerCase() == clean.toLowerCase(),
    );
    _recentSearchQueries.insert(0, clean);
    if (_recentSearchQueries.length > 12) _recentSearchQueries.removeLast();
    searchHistoryRevision.value++;
    notifyListeners();
    await _persistHistory();
  }

  Future<void> clearSearchQueries() async {
    _recentSearchQueries.clear();
    searchHistoryRevision.value++;
    notifyListeners();
    await _persistHistory();
  }

  Future<void> recordSelectedSearchTrack(PlayerTrack track) async {
    _recentSearchTracks.removeWhere((item) => _sameTrack(item, track));
    _recentSearchTracks.insert(0, track);
    if (_recentSearchTracks.length > 20) _recentSearchTracks.removeLast();
    searchHistoryRevision.value++;
    notifyListeners();
    await _persistHistory();
  }

  Future<void> removeSelectedSearchTrack(PlayerTrack track) async {
    _recentSearchTracks.removeWhere((item) => _sameTrack(item, track));
    searchHistoryRevision.value++;
    notifyListeners();
    await _persistHistory();
  }

  Future<void> _recordRecentlyPlayed(PlayerTrack track) async {
    _recentlyPlayed.removeWhere((item) =>
        item.deezerId != null && item.deezerId == track.deezerId);
    _recentlyPlayed.removeWhere((item) =>
        item.deezerId == null &&
        item.title == track.title &&
        item.artist == track.artist);
    _recentlyPlayed.insert(0, track);
    final playKey = _trackKey(track);
    _playCounts[playKey] = (_playCounts[playKey] ?? 0) + 1;
    if (_recentlyPlayed.length > 20) _recentlyPlayed.removeLast();
    _refreshRecommendations();
    notifyListeners();
    await _persistHistory();
  }

  String exportBackup() {
    final settings = PlaybackSettings.instance;
    Map<String, dynamic> portable(PlayerTrack track) =>
        Map<String, dynamic>.from(_trackToJson(track))
          ..remove('localAudioPath')
          ..remove('localArtworkPath');
    return Backup(
      playlists: [
        for (final playlist in _playlists)
          if (playlist.id != downloadsPlaylistId &&
              playlist.id != offlinePlaylistId)
            <String, dynamic>{
              'id': playlist.id,
              'name': playlist.name,
              'isBookmarked': playlist.isBookmarked,
              'tracks': playlist.tracks.map(portable).toList(),
            },
      ],
      artists: _favoriteArtists,
      excludedTags: _excludedTags.toList(),
      settings: <String, dynamic>{
        'quality': settings.quality.name,
        'dataSaver': settings.dataSaver,
        'fadeSeconds': settings.fadeSeconds,
        'autoOffline': settings.autoOffline,
      },
    ).encode(DateTime.now());
  }

  /// Adds what the backup holds and removes nothing. Returns how many tracks
  /// were added.
  Future<int> restoreBackup(String text) async {
    final backup = Backup.decode(text);
    var added = 0;
    final updated = [..._playlists];
    for (final item in backup.playlists) {
      final id = item['id'] as String;
      if (id == downloadsPlaylistId || id == offlinePlaylistId) continue;
      var index = updated.indexWhere((playlist) => playlist.id == id);
      if (index < 0) {
        updated.add(MusicPlaylist(
          id: id,
          name: item['name'] as String,
          isBookmarked: item['isBookmarked'] == true,
        ));
        index = updated.length - 1;
      }
      final tracks = [...updated[index].tracks];
      for (final row in item['tracks'] as List) {
        if (row is! Map) continue;
        final track = _trackFromJson(<String, dynamic>{
          ...Map<String, dynamic>.from(row),
          'localAudioPath': null,
          'localArtworkPath': null,
        });
        if (track == null || tracks.any((old) => _sameTrack(old, track))) {
          continue;
        }
        tracks.add(track);
        added++;
      }
      updated[index] = updated[index].copyWith(tracks: tracks);
    }
    _playlists = updated;
    notifyListeners();
    await _persistPlaylists();

    await setFavoriteArtists([..._favoriteArtists, ...backup.artists]);
    await setExcludedTags({..._excludedTags, ...backup.excludedTags});
    final settings = PlaybackSettings.instance;
    final saved = backup.settings;
    for (final quality in AudioQuality.values) {
      if (quality.name == saved['quality']) await settings.setQuality(quality);
    }
    if (saved['dataSaver'] is bool) {
      await settings.setDataSaver(saved['dataSaver'] as bool);
    }
    if (saved['fadeSeconds'] is int) {
      await settings.setFadeSeconds(saved['fadeSeconds'] as int);
    }
    if (saved['autoOffline'] is bool) {
      await settings.setAutoOffline(saved['autoOffline'] as bool);
    }
    return added;
  }

  Map<String, Object?> _trackToJson(PlayerTrack track) => <String, Object?>{
    'title': track.title,
    'artist': track.artist,
    'album': track.album,
    'duration': track.duration.inSeconds,
    'imageUrl': track.imageUrl,
    'previewUrl': track.previewUrl,
    'deezerId': track.deezerId,
    'videoId': track.videoId,
    'deezerLink': track.deezerLink,
    'artistImageUrl': track.artistImageUrl,
    'deezerArtistId': track.deezerArtistId,
    'deezerAlbumId': track.deezerAlbumId,
    'albumTrackCount': track.albumTrackCount,
    'localAudioPath': track.localAudioPath,
    'localArtworkPath': track.localArtworkPath,
    'recommendationAffinity': track.recommendationAffinity,
  };

  PlayerTrack? _trackFromJson(dynamic raw) {
    if (raw is! Map) return null;
    final title = (raw['title'] ?? '').toString();
    final artist = (raw['artist'] ?? '').toString();
    if (title.isEmpty || artist.isEmpty) return null;
    int? intValue(dynamic value) => value is num ? value.toInt() : null;
    return PlayerTrack(
      title: title,
      artist: artist,
      album: (raw['album'] ?? '').toString(),
      color: const Color(0xFF343943),
      icon: Icons.music_note_rounded,
      duration: Duration(seconds: intValue(raw['duration']) ?? 0),
      imageUrl: _largeCover(raw['imageUrl']?.toString()),
      previewUrl: raw['previewUrl']?.toString(),
      deezerId: intValue(raw['deezerId']),
      videoId: raw['videoId']?.toString(),
      deezerLink: raw['deezerLink']?.toString(),
      artistImageUrl: raw['artistImageUrl']?.toString(),
      deezerArtistId: intValue(raw['deezerArtistId']),
      deezerAlbumId: intValue(raw['deezerAlbumId']),
      albumTrackCount: intValue(raw['albumTrackCount']),
      localAudioPath: raw['localAudioPath']?.toString(),
      localArtworkPath: raw['localArtworkPath']?.toString(),
      recommendationAffinity: raw['recommendationAffinity'] is num
          ? (raw['recommendationAffinity'] as num)
              .toDouble()
              .clamp(0.0, 1.0)
              .toDouble()
          : 0,
    );
  }

  List<PlayerTrack> _readStoredTracks(String? encoded) {
    if (encoded == null || encoded.isEmpty) return <PlayerTrack>[];
    try {
      final decoded = jsonDecode(encoded);
      if (decoded is! List) return <PlayerTrack>[];
      return decoded.map(_trackFromJson).whereType<PlayerTrack>().toList();
    } catch (_) {
      return <PlayerTrack>[];
    }
  }

  List<Map<String, dynamic>> _readStoredArtists(String? encoded) {
    if (encoded == null || encoded.isEmpty) return <Map<String, dynamic>>[];
    try {
      final decoded = jsonDecode(encoded);
      if (decoded is! List) return <Map<String, dynamic>>[];
      return decoded.whereType<Map>().map((item) {
        final name = (item['name'] ?? '').toString().trim();
        final id = item['id'];
        return <String, dynamic>{
          if (id is num) 'id': id.toInt(),
          'name': name,
          'picture': (item['picture'] ?? '').toString(),
        };
      }).where((item) => (item['name'] as String).isNotEmpty).toList();
    } catch (_) {
      return <Map<String, dynamic>>[];
    }
  }

  Future<void> _persistHistory() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setStringList(_recentSearchesKey, _recentSearchQueries);
      await preferences.setString(
        _recentSearchArtistsKey,
        jsonEncode(_recentSearchedArtists),
      );
      await preferences.setStringList(_favoriteArtistsKey, _favoriteArtists);
      await preferences.setString(
        _recentSearchTracksKey,
        jsonEncode(_recentSearchTracks.map(_trackToJson).toList()),
      );
      await preferences.setString(
        _recentlyPlayedKey,
        jsonEncode(_recentlyPlayed.map(_trackToJson).toList()),
      );
      await preferences.setString(_playCountsKey, jsonEncode(_playCounts));
    } catch (_) {
      // Keep the in-memory history if local storage is unavailable.
    }
  }

  MusicPlaylist? playlistById(String id) {
    for (final playlist in _playlists) {
      if (playlist.id == id) return playlist;
    }
    return null;
  }

  Future<bool> updatePlaylistDetails(
    String playlistId, {
    String? name,
    String? coverPath,
    bool clearCoverPath = false,
  }) async {
    final index = _playlists.indexWhere((playlist) => playlist.id == playlistId);
    if (index < 0 || _playlists[index].isSystem) return false;

    final cleanName = name?.trim();
    if (cleanName != null && cleanName.isEmpty) {
      throw const FormatException('Название плейлиста не может быть пустым.');
    }
    if (cleanName != null &&
        _playlists.any((playlist) =>
            playlist.id != playlistId &&
            playlist.name.toLowerCase() == cleanName.toLowerCase())) {
      throw const FormatException('Плейлист с таким названием уже существует.');
    }

    final updated = [..._playlists];
    updated[index] = updated[index].copyWith(
      name: cleanName,
      coverPath: coverPath,
      clearCoverPath: clearCoverPath,
    );
    _playlists = updated;
    notifyListeners();
    await _persistPlaylists();
    return true;
  }

  /// Moves a track to its exact final position without implicit reordering animations.
  Future<void> movePlaylistTrack(
    String playlistId,
    int fromIndex,
    int toIndex,
  ) async {
    final playlistIndex =
        _playlists.indexWhere((playlist) => playlist.id == playlistId);
    if (playlistIndex < 0) return;

    final tracks = _playlists[playlistIndex].tracks;
    if (fromIndex < 0 ||
        fromIndex >= tracks.length ||
        toIndex < 0 ||
        toIndex >= tracks.length ||
        fromIndex == toIndex) {
      return;
    }

    final moved = [...tracks];
    final track = moved.removeAt(fromIndex);
    moved.insert(toIndex, track);
    final updated = [..._playlists];
    updated[playlistIndex] = _playlists[playlistIndex].copyWith(tracks: moved);
    _playlists = updated;
    notifyListeners();
    await _persistPlaylists();
  }

  Future<void> reorderPlaylistTracks(
    String playlistId,
    int oldIndex,
    int newIndex,
  ) async {
    final index = _playlists.indexWhere((playlist) => playlist.id == playlistId);
    if (index < 0) return;

    final currentTracks = _playlists[index].tracks;
    if (oldIndex < 0 ||
        oldIndex >= currentTracks.length ||
        newIndex < 0 ||
        newIndex > currentTracks.length) {
      return;
    }
    if (newIndex > oldIndex) newIndex--;
    if (newIndex == oldIndex ||
        newIndex < 0 ||
        newIndex >= currentTracks.length) {
      return;
    }

    final reorderedTracks = [...currentTracks];
    final movedTrack = reorderedTracks.removeAt(oldIndex);
    reorderedTracks.insert(newIndex, movedTrack);
    final updated = [..._playlists];
    updated[index] = _playlists[index].copyWith(tracks: reorderedTracks);
    _playlists = updated;
    notifyListeners();
    await _persistPlaylists();
  }

  bool _sameTrack(PlayerTrack first, PlayerTrack second) {
    if (first.deezerId != null && second.deezerId != null) {
      return first.deezerId == second.deezerId;
    }
    if (first.videoId != null && second.videoId != null) {
      return first.videoId == second.videoId;
    }
    return first.title == second.title && first.artist == second.artist;
  }

  void _recordGlobalPlay(PlayerTrack track) {
    final deezerId = track.deezerId;
    if (deezerId == null || !FlowLyApiService.instance.isConfigured) return;

    final source = track.localAudioPath != null
        ? 'local_file'
        : _isFullTrackSource
            ? 'newpipe'
            : 'deezer_preview';
    final generation = ++_recommendationRefreshGeneration;

    // Event upload runs outside the playback pipeline. Refresh the server feed
    // after the event is accepted so its ranking can include this listening.
    unawaited(() async {
      try {
        await FlowLyApiService.instance.recordPlay(deezerId, source: source);
        if (generation != _recommendationRefreshGeneration) return;
        await Future.wait([
          _loadGlobalPopularTracks(),
          _loadRemoteRecommendations(),
        ]);
      } catch (_) {
        // Playback and local recommendations must not depend on analytics.
      }
    }());
  }

  Future<void> _loadGlobalPopularTracks() async {
    if (!FlowLyApiService.instance.isConfigured) return;
    try {
      final rows = await FlowLyApiService.instance.fetchPopularTracks(
        limit: 8,
        days: 30,
      );
      _globalPopularTracks = rows.map((item) {
        final artist = item['artist'] is Map
            ? item['artist'] as Map
            : const <String, dynamic>{};
        final album = item['album'] is Map
            ? item['album'] as Map
            : const <String, dynamic>{};
        final id = item['id'];
        final duration = item['duration'];
        final title = (item['title'] ?? '').toString();
        final artistName = (artist['name'] ?? '').toString();
        if (id is! num || title.isEmpty || artistName.isEmpty) return null;
        return PlayerTrack(
          title: title,
          artist: artistName,
          album: (album['title'] ?? '').toString(),
          color: const Color(0xFF343943),
          icon: Icons.music_note_rounded,
          duration: Duration(seconds: duration is num ? duration.toInt() : 0),
          imageUrl: _largeCover((album['cover_xl'] ?? album['cover_big'])?.toString()),
          previewUrl: (item['preview'] ?? '').toString().isEmpty
              ? null
              : (item['preview'] ?? '').toString(),
          deezerId: id.toInt(),
          deezerLink: item['link']?.toString(),
          artistImageUrl: (artist['picture_xl'] ?? artist['picture_big'])?.toString(),
        );
      }).whereType<PlayerTrack>().toList(growable: false);
      notifyListeners();
    } catch (_) {
      // Preserve an empty state rather than showing Deezer's global chart.
    }
  }

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    SharedPreferences? preferences;
    try {
      preferences = await SharedPreferences.getInstance();
      _recentSearchQueries
        ..clear()
        ..addAll(preferences.getStringList(_recentSearchesKey) ?? const <String>[]);
      _recentSearchTracks
        ..clear()
        ..addAll(_readStoredTracks(preferences.getString(_recentSearchTracksKey)));
      _recentSearchedArtists
        ..clear()
        ..addAll(_readStoredArtists(preferences.getString(_recentSearchArtistsKey)));
      _favoriteArtists
        ..clear()
        ..addAll(preferences.getStringList(_favoriteArtistsKey) ?? const <String>[]);
      _excludedTags
        ..clear()
        ..addAll(preferences.getStringList(_excludedTagsKey) ?? const <String>[]);
      _disliked
        ..clear()
        ..addAll(preferences.getStringList(_dislikedKey) ?? const <String>[]);
      _artistPool.select(_favoriteArtists);
      _artistPool.restore(_readStoredPool(preferences.getString(_artistPoolKey)));
      unawaited(_refreshArtistPool());
      _recentlyPlayed
        ..clear()
        ..addAll(_readStoredTracks(preferences.getString(_recentlyPlayedKey)));
      final savedPlayCounts = preferences.getString(_playCountsKey);
      if (savedPlayCounts != null) {
        try {
          final decodedCounts = jsonDecode(savedPlayCounts);
          if (decodedCounts is Map) {
            _playCounts
              ..clear()
              ..addEntries(decodedCounts.entries.where((entry) => entry.key is String && entry.value is num)
                  .map((entry) => MapEntry(entry.key as String, (entry.value as num).toInt())));
          }
        } catch (_) {
          _playCounts.clear();
        }
      }
      _recommendationCandidates
        ..clear()
        ..addAll(
          _readStoredTracks(
            preferences.getString(_recommendationCandidatesKey),
          ).take(120),
        );

      final encoded = preferences.getString(_playlistStorageKey);
      if (encoded != null) {
        Object? decoded;
        try {
          decoded = jsonDecode(encoded);
        } catch (_) {
          // Preserve damaged user data before writing a clean playlist snapshot.
          await preferences.setString('$_playlistStorageKey.corrupt', encoded);
        }
        if (decoded is List) {
          final loaded = <MusicPlaylist>[];
          for (final item in decoded) {
            if (item is! Map) continue;
            final id = item['id'];
            final name = item['name'];
            if (id is! String || name is! String) continue;
            final coverPath = item['coverPath'];
            final tracks = <PlayerTrack>[];
            final savedTracks = item['tracks'];
            if (savedTracks is List) {
              for (final saved in savedTracks) {
                if (saved is! Map) continue;
                if (saved['title'] is! String || saved['artist'] is! String) continue;
                final restored = _trackFromJson(saved);
                if (restored != null) tracks.add(restored);
              }
            }
            loaded.add(MusicPlaylist(
              id: id,
              name: id == downloadsPlaylistId
                  ? 'Скачанные'
                  : id == offlinePlaylistId
                      ? _offlineName
                      : id == favoritesPlaylistId
                          ? 'Избранное'
                          : name,
              tracks: tracks,
              isSystem: item['isSystem'] == true ||
                  id == favoritesPlaylistId ||
                  id == downloadsPlaylistId ||
                  id == offlinePlaylistId,
              coverPath: coverPath is String ? coverPath : null,
              isBookmarked: item['isBookmarked'] == true,
            ));
          }
          _playlists = loaded;
        }
      }
      _ensureSystemPlaylists();
      await _persistPlaylists(preferences: preferences);
    } catch (_) {
      // Catalog loading is independent from preferences or local-library errors.
      _ensureSystemPlaylists();
    }

    unawaited(_cacheExistingLibraryArtwork());
    await _cleanupPartialDownloads();
    _refreshRecommendations();
    searchHistoryRevision.value++;
    notifyListeners();

    // Catalog discovery is deliberately non-blocking: the local library and
    // favorites are ready before the UI starts, even with no network.
    unawaited(_loadCatalog());
    unawaited(_loadGlobalPopularTracks());
    unawaited(_initializeRecommendationBackend());
  }

  void _mergeCatalogTracks(Iterable<PlayerTrack> incoming) {
    // Refresh the remote chart without discarding tracks already present in
    // the in-memory catalog (e.g. imported/local discovery candidates).
    final merged = <String, PlayerTrack>{};
    for (final track in [...catalog, ...incoming]) {
      final key = '${track.title.trim().toLowerCase()}|${track.artist.trim().toLowerCase()}';
      if (key != '|') merged.putIfAbsent(key, () => track);
    }
    catalog = merged.values.toList(growable: false);
  }

  Future<void> _loadCatalog() async {
    // The configured FlowLy API is the source of playable catalog IDs.
    // Its chart endpoint caches tracks before the client requests /stream.
    if (FlowLyApiService.instance.isConfigured) {
      try {
        final rows = await FlowLyApiService.instance.fetchPopularTracks(limit: 40);
        final mapped = rows.map((item) => _fromApiTrack(item))
            .whereType<PlayerTrack>().toList(growable: false);
        if (mapped.isEmpty) return;
        _mergeCatalogTracks(mapped);
        // Only before the first selection: a chart must never become autoplay.
        if (_playQueue.isEmpty && _currentTrack.title.isEmpty) {
          _playQueue = List<PlayerTrack>.from(catalog);
        }
        _refreshRecommendations();
        notifyListeners();
      } catch (_) {
        // Do not introduce uncached Deezer IDs when the backend is configured.
      }
      return;
    }

    try {
      final remoteTracks = await DeezerService.instance.fetchChart(limit: 40);
      if (remoteTracks.isEmpty) return;
      _mergeCatalogTracks(remoteTracks.map((item) => _fromDeezer(item)));
      _refreshRecommendations();
      notifyListeners();
    } catch (_) {
      // Cached candidates and the local library remain usable offline.
    }
  }

  void _refreshRecommendations() {
    final candidates = <String, PlayerTrack>{};
    for (final track in [...catalog, ..._recommendationCandidates]) {
      final key = track.deezerId?.toString() ??
          '${track.title.toLowerCase()}|${track.artist.toLowerCase()}';
      final previous = candidates[key];
      if (previous == null ||
          track.recommendationAffinity > previous.recommendationAffinity) {
        candidates[key] = track;
      }
    }
    final favorites = playlistById(favoritesPlaylistId)?.tracks ??
        const <PlayerTrack>[];
    final allowed = candidates.values.where(_isRecommendable).toList();
    final noSignals = _recentlyPlayed.isEmpty && favorites.isEmpty;
    if (noSignals && _favoriteArtists.isEmpty) {
      // Cold start: show the available chart/discovery candidates until the
      // user has supplied enough listening signals for personalization.
      _recommendations = List<PlayerTrack>.unmodifiable(allowed.take(24));
      return;
    }
    final ranked = MusicRecommendationEngine.recommend(
      history: _recentlyPlayed,
      favorites: favorites,
      favoriteArtistNames: _favoriteArtists,
      candidates: allowed,
      limit: 24,
    );
    final own = uniqueTracks(
      _artistPool.tracks.where(_isRecommendable),
      exclude: [..._recentlyPlayed, ...favorites],
    );
    final related = _artistPool.related.where(_isRecommendable);
    if (own.isEmpty && related.isEmpty) {
      _recommendations = ranked;
      return;
    }
    // Without listening history the chart must not dilute the chosen artists.
    _recommendations = List<PlayerTrack>.unmodifiable(blendFavorites(
      favorites: own,
      others: noSignals ? [...related] : [...ranked, ...related],
    ));
  }

  Future<void> _cacheRecommendationCandidates() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString(
        _recommendationCandidatesKey,
        jsonEncode(
          _recommendationCandidates
              .take(120)
              .map(_trackToJson)
              .toList(growable: false),
        ),
      );
    } catch (_) {
      // Recommendations remain available for the current session.
    }
  }

  Future<void> _cacheExistingLibraryArtwork() async {
    var changed = false;
    final updated = [..._playlists];
    for (var i = 0; i < updated.length; i++) {
      final playlist = updated[i];
      if (playlist.id != favoritesPlaylistId &&
          playlist.id != downloadsPlaylistId &&
          playlist.id != offlinePlaylistId) continue;
      final tracks = <PlayerTrack>[];
      for (final track in playlist.tracks) {
        final cached = await _cacheTrackArtwork(track);
        tracks.add(cached);
        if (cached.localArtworkPath != track.localArtworkPath) changed = true;
      }
      if (tracks.isNotEmpty) updated[i] = playlist.copyWith(tracks: tracks);
    }
    if (changed) {
      _playlists = updated;
      await _persistPlaylists();
      notifyListeners();
    }
  }

  Future<void> _cleanupPartialDownloads() async {
    try {
      final root = await getApplicationSupportDirectory();
      final directory = Directory('${root.path}/FlowLy/downloads');
      if (!await directory.exists()) return;
      await for (final entity in directory.list()) {
        if (entity is File && entity.path.endsWith('.part')) {
          try {
            await entity.delete();
          } catch (_) {
            // A stale partial file must not block startup.
          }
        }
      }
    } catch (_) {
      // Storage cleanup is best-effort.
    }
  }

  void _ensureSystemPlaylists() {
    // These two collections are always app-local. Never resolve them through Deezer.
    final favoritesIndex = _playlists.indexWhere(
      (playlist) => playlist.id == favoritesPlaylistId,
    );
    if (favoritesIndex < 0) {
      _playlists.insert(0, MusicPlaylist(
        id: favoritesPlaylistId,
        name: 'Избранное',
        isSystem: true,
      ));
    } else {
      final existing = _playlists[favoritesIndex];
      _playlists[favoritesIndex] = MusicPlaylist(
        id: favoritesPlaylistId,
        name: 'Избранное',
        tracks: existing.tracks,
        isSystem: true,
      );
    }

    final downloadsIndex = _playlists.indexWhere(
      (playlist) => playlist.id == downloadsPlaylistId,
    );
    if (downloadsIndex < 0) {
      final index = _playlists.indexWhere(
        (playlist) => playlist.id == favoritesPlaylistId,
      );
      _playlists.insert(index + 1, MusicPlaylist(
        id: downloadsPlaylistId,
        name: 'Скачанные',
        isSystem: true,
      ));
    } else {
      final existing = _playlists[downloadsIndex];
      _playlists[downloadsIndex] = MusicPlaylist(
        id: downloadsPlaylistId,
        name: 'Скачанные',
        tracks: existing.tracks,
        isSystem: true,
      );
    }
  
    if (playlistById(offlinePlaylistId) == null) {
      final after = _playlists.indexWhere((p) => p.id == downloadsPlaylistId);
      _playlists.insert(after + 1, MusicPlaylist(
        id: offlinePlaylistId,
        name: _offlineName,
        isSystem: true,
      ));
    }
  }

  Future<void> _persistPlaylists({
    SharedPreferences? preferences,
  }) async {
    try {
      final store = preferences ?? await SharedPreferences.getInstance();
      final data = _playlists.map((playlist) => <String, Object>{
        'id': playlist.id,
        'name': playlist.name,
        'isSystem': playlist.isSystem,
        'isBookmarked': playlist.isBookmarked,
        if (playlist.coverPath != null) 'coverPath': playlist.coverPath!,
        'tracks': playlist.tracks.map(_trackToJson).toList(),
      }).toList();
      await store.setString(_playlistStorageKey, jsonEncode(data));
    } catch (_) {
      // In-memory operations still work if a platform store is unavailable.
    }
  }

  Future<MusicPlaylist> createPlaylist(
    String name, {
    PlayerTrack? initialTrack,
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) {
      throw const FormatException('Название плейлиста не может быть пустым.');
    }
    final existing = _playlists.where(
      (playlist) => playlist.name.toLowerCase() == cleanName.toLowerCase(),
    );
    if (existing.isNotEmpty) {
      final playlist = existing.first;
      if (initialTrack != null) {
        await addTrackToPlaylist(playlist.id, initialTrack);
      }
      return playlistById(playlist.id) ?? playlist;
    }
    final playlist = MusicPlaylist(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      name: cleanName,
      tracks: initialTrack == null ? const <PlayerTrack>[] : [initialTrack],
      isBookmarked: true,
    );
    _playlists = [..._playlists, playlist];
    notifyListeners();
    await _persistPlaylists();
    return playlist;
  }


  /// Removes a playlist the listener made; the app's own lists stay.
  Future<void> deletePlaylist(String playlistId) async {
    final playlist = playlistById(playlistId);
    if (playlist == null || playlist.isSystem) return;
    _playlists = [
      for (final item in _playlists)
        if (item.id != playlistId) item,
    ];
    notifyListeners();
    await _persistPlaylists();
  }

  /// Creates a playlist from a Deezer link or a pasted track list.
  Future<({String name, int added, List<String> missing})> importPlaylist(
    String input, {
    String name = '',
    void Function(int done, int total)? onProgress,
  }) async {
    var title = name.trim();
    final found = <PlayerTrack>[];
    final missing = <String>[];

    var playlistId = deezerPlaylistId(input);
    final short = deezerShortLink(input);
    if (playlistId == null && short != null) {
      playlistId = await _followShortLink(short);
      if (playlistId == null) {
        throw const FormatException(
          'Не удалось открыть короткую ссылку. Вставьте полную ссылку на плейлист.',
        );
      }
    }

    final youtubeId = youtubePlaylistId(input);
    if (playlistId != null) {
      final playlist = await DeezerService.instance.fetchPlaylist(playlistId);
      if (title.isEmpty) title = playlist.title;
      found.addAll(playlist.tracks.map(_fromDeezer));
    } else {
      final entries =
          youtubeId == null ? parseTrackList(input) : const <ImportEntry>[];
      if (youtubeId != null) {
        // YouTube's own metadata and upload: nothing to match, nothing lost.
        final playlist = await _fetchYoutubePlaylist(youtubeId);
        if (title.isEmpty) title = playlist.title;
        found.addAll(playlist.tracks.map(_fromYoutube).whereType<PlayerTrack>());
      } else if (entries.isEmpty) {
        throw const FormatException(
          'Нужна ссылка на плейлист Deezer или YouTube Music, CSV '
          'или строки «Артист - Название».',
        );
      }
      // A few at a time, so that the server is not flooded.
      for (var start = 0; start < entries.length; start += 4) {
        final batch = entries.skip(start).take(4).toList();
        final matches = await Future.wait(batch.map(_findImported));
        for (var i = 0; i < batch.length; i++) {
          final match = matches[i];
          if (match == null) {
            missing.add('${batch[i].artist} - ${batch[i].title}');
          } else {
            found.add(match);
          }
        }
        onProgress?.call(start + batch.length, entries.length);
      }
    }

    if (found.isEmpty) {
      throw const FormatException('Ни одного трека не найдено.');
    }
    if (title.isEmpty) title = 'Импорт';
    final playlist = await createPlaylist(title);
    var added = 0;
    for (final track in found) {
      if (await addTrackToPlaylist(playlist.id, track)) added++;
    }
    return (name: playlist.name, added: added, missing: missing);
  }

  Future<YoutubePlaylist> _fetchYoutubePlaylist(String id) async {
    if (id.startsWith('RD')) {
      throw const FormatException(
        'Это микс YouTube Music, он у каждого свой и по ссылке не открывается. '
        'Сохраните его в обычный плейлист и вставьте ссылку на него.',
      );
    }
    try {
      return await NewPipeStreamService.instance.fetchPlaylist(id);
    } catch (error) {
      final reason = error is PlatformException ? error.message : null;
      throw FormatException(
        'Не удалось открыть плейлист YouTube Music. Проверьте, что доступ '
        '«Открытый» или «По ссылке».${reason == null ? '' : ' ($reason)'}',
      );
    }
  }

  PlayerTrack? _fromYoutube(YoutubeItem item) {
    if (item.videoId.isEmpty || item.title.isEmpty) return null;
    final entry = youtubeEntry(item.title, item.uploader);
    return PlayerTrack(
      title: entry.title,
      artist: entry.artist.isEmpty ? 'YouTube Music' : entry.artist,
      color: const Color(0xFF343943),
      icon: Icons.music_note_rounded,
      duration: Duration(seconds: item.duration),
      imageUrl: item.thumbnail.isEmpty ? null : item.thumbnail,
      videoId: item.videoId,
    );
  }

  Future<PlayerTrack?> _findImported(ImportEntry entry) async {
    final query = '${entry.artist.split(RegExp(r'[,;]')).first} - ${entry.title}';
    bool matches(PlayerTrack track) =>
        isSameSong(entry, track.title, track.artist);

    try {
      final rows = await DeezerService.instance.searchTracks(query, limit: 10);
      for (final track in rows.map(_fromDeezer)) {
        if (matches(track)) return track;
      }
    } catch (_) {
      // Try the FlowLy search below.
    }
    if (!FlowLyApiService.instance.isConfigured) return null;
    try {
      final rows = await FlowLyApiService.instance
          .searchTracks(query)
          .timeout(const Duration(seconds: 15));
      for (final track in rows.map(_fromApiTrack).whereType<PlayerTrack>()) {
        if (matches(track)) return track;
      }
    } catch (_) {
      // Reported to the user as not found.
    }
    return null;
  }

  Future<int?> _followShortLink(Uri link) async {
    final client = http.Client();
    try {
      var current = link;
      for (var hop = 0; hop < 4; hop++) {
        final request = http.Request('GET', current)..followRedirects = false;
        final response =
            await client.send(request).timeout(const Duration(seconds: 12));
        final location = response.headers['location'];
        if (location == null) return null;
        final id = deezerPlaylistId(Uri.decodeFull(location));
        if (id != null) return id;
        current = current.resolve(location);
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }

  bool isAlbumSaved(int albumId) =>
      _playlists.any((playlist) => playlist.id == 'saved_album_$albumId');

  Future<bool> toggleSavedAlbum({
    required int albumId,
    required String title,
    required Iterable<PlayerTrack> tracks,
  }) async {
    final id = 'saved_album_$albumId';
    final index = _playlists.indexWhere((playlist) => playlist.id == id);
    if (index >= 0) {
      _playlists = [..._playlists]..removeAt(index);
      notifyListeners();
      await _persistPlaylists();
      return false;
    }
    final savedTracks = tracks.toList(growable: false);
    if (savedTracks.isEmpty) return false;
    _playlists = [
      ..._playlists,
      MusicPlaylist(id: id, name: title, tracks: savedTracks),
    ];
    notifyListeners();
    await _persistPlaylists();
    return true;
  }

  Future<bool> addTrackToPlaylist(String playlistId, PlayerTrack track) async {
    final index = _playlists.indexWhere((playlist) => playlist.id == playlistId);
    if (index < 0) return false;
    final playlist = _playlists[index];
    if (playlist.tracks.any((item) => _sameTrack(item, track))) return false;
    // Сначала меняем состояние (без await), чтобы «сердце» переключалось сразу
    // и параллельные нажатия не затирали друг друга старым снимком плейлиста.
    final updated = [..._playlists];
    updated[index] = playlist.copyWith(tracks: [...playlist.tracks, track]);
    _playlists = updated;
    if (track.deezerId != null) {
      if (playlistId == favoritesPlaylistId) {
        unawaited(FlowLyApiService.instance.recordEvent(
          deezerId: track.deezerId!,
          eventType: 'like',
        ));
      } else if (playlistId != downloadsPlaylistId &&
          playlistId != offlinePlaylistId) {
        unawaited(FlowLyApiService.instance.recordEvent(
          deezerId: track.deezerId!,
          eventType: 'playlist_add',
        ));
      }
    }
    if (playlistId == favoritesPlaylistId) _refreshRecommendations();
    notifyListeners();
    await _persistPlaylists();
    if (playlistId == favoritesPlaylistId) await _attachFavoriteArtwork(track);
    return true;
  }

  Future<void> _attachFavoriteArtwork(PlayerTrack track) async {
    final cached = await _cacheTrackArtwork(track);
    if (identical(cached, track)) return;
    final index = _playlists.indexWhere((p) => p.id == favoritesPlaylistId);
    if (index < 0) return;
    final tracks = [..._playlists[index].tracks];
    final at = tracks.indexWhere((item) => _sameTrack(item, track));
    if (at < 0) return; // лайк уже сняли, пока качалась обложка
    tracks[at] = cached;
    final updated = [..._playlists];
    updated[index] = updated[index].copyWith(tracks: tracks);
    _playlists = updated;
    notifyListeners();
    await _persistPlaylists();
  }

  Future<int> addTracksToPlaylist(
    String playlistId,
    Iterable<PlayerTrack> tracks,
  ) async {
    final index = _playlists.indexWhere((playlist) => playlist.id == playlistId);
    if (index < 0) return 0;

    final playlist = _playlists[index];
    final updatedTracks = [...playlist.tracks];
    final addedTracks = <PlayerTrack>[];
    var addedCount = 0;
    for (final originalTrack in tracks) {
      if (updatedTracks.any((item) => _sameTrack(item, originalTrack))) continue;
      final track = playlistId == favoritesPlaylistId
          ? await _cacheTrackArtwork(originalTrack)
          : originalTrack;
      updatedTracks.add(track);
      addedTracks.add(track);
      addedCount++;
    }
    if (addedCount == 0) return 0;

    final updatedPlaylists = [..._playlists];
    updatedPlaylists[index] = playlist.copyWith(tracks: updatedTracks);
    _playlists = updatedPlaylists;
    if (playlistId == favoritesPlaylistId) {
      _refreshRecommendations();
    }
    if (playlistId != downloadsPlaylistId &&
        playlistId != offlinePlaylistId) {
      for (final track in addedTracks) {
        if (track.deezerId == null) continue;
        unawaited(FlowLyApiService.instance.recordEvent(
          deezerId: track.deezerId!,
          eventType: playlistId == favoritesPlaylistId ? 'like' : 'playlist_add',
        ));
      }
    }
    notifyListeners();
    await _persistPlaylists();
    return addedCount;
  }

  Future<bool> removeTrackFromPlaylist(
    String playlistId,
    PlayerTrack track,
  ) async {
    final index = _playlists.indexWhere((playlist) => playlist.id == playlistId);
    if (index < 0) return false;
    final playlist = _playlists[index];
    if (!playlist.tracks.any((item) => _sameTrack(item, track))) return false;
    final removed = playlist.tracks.firstWhere((item) => _sameTrack(item, track));
    final updated = [..._playlists];
    updated[index] = playlist.copyWith(
      tracks: playlist.tracks.where((item) => !_sameTrack(item, track)),
    );
    _playlists = updated;
    if (playlistId == favoritesPlaylistId) {
      _refreshRecommendations();
      if (track.deezerId != null) {
        unawaited(FlowLyApiService.instance.recordEvent(
          deezerId: track.deezerId!,
          eventType: 'unlike',
        ));
      }
    }
    // The same file can be listed in both download playlists.
    if ((playlistId == downloadsPlaylistId ||
            playlistId == offlinePlaylistId) &&
        removed.localAudioPath != null &&
        !savedTracks.any(
          (item) => item.localAudioPath == removed.localAudioPath,
        )) {
      try {
        final file = File(removed.localAudioPath!);
        if (await file.exists()) await file.delete();
      } catch (_) {
        // A stale or unavailable file must not block library updates.
      }
    }
    notifyListeners();
    await _persistPlaylists();
    return true;
  }

  Duration get position => _hasAudioSource ? _audioPlayer.position : Duration.zero;

  Duration _countedPosition = Duration.zero;
  String _countedTrack = '';
  int _uncountedMs = 0;
  final Map<int, List<String>> _albumGenres = {};

  /// Adds the played time to the musical profile; seeks are not counted.
  void _countListening(Duration position) {
    final track = _currentTrack;
    final key = '${track.artist}|${track.title}';
    final step = (position - _countedPosition).inMilliseconds;
    final sameTrack = key == _countedTrack;
    _countedPosition = position;
    _countedTrack = key;
    if (!sameTrack || !_isPlaying || step <= 0 || step > 2000) return;
    _uncountedMs += step;
    if (_uncountedMs < 5000) return;
    final seconds = _uncountedMs ~/ 1000;
    _uncountedMs -= seconds * 1000;
    unawaited(_recordListening(track, seconds));
  }

  Future<void> _recordListening(PlayerTrack track, int seconds) async {
    var genres = [for (final tag in _currentTrackTags.take(2)) tag.name];
    final albumId = track.deezerAlbumId;
    if (genres.isEmpty && albumId != null) {
      try {
        genres = _albumGenres[albumId] ??=
            await DeezerService.instance.fetchAlbumGenres(albumId);
      } catch (_) {
        // The time is counted without a genre.
      }
    }
    await ListeningStats.instance.add(
      listened: seconds,
      artist: primaryArtist(track.artist),
      track: '${track.artist} - ${track.title}',
      genres: genres,
    );
  }

  PlayerTrack trackFromDeezer(DeezerTrackData data) => _fromDeezer(data);

  void _prefetchLyrics(PlayerTrack track) {
    // A downloaded track keeps its text for listening without a network.
    if (_downloadedTracks.any((item) => _sameTrack(item, track))) {
      unawaited(_keepLyrics(track));
      return;
    }
    unawaited(
      LrclibService.instance.fetch(
        deezerId: track.deezerId,
        title: track.title,
        artist: track.artist,
        album: track.album,
        duration: track.duration,
      ).catchError((Object _) => null),
    );
  }

  Future<void> _keepLyrics(PlayerTrack track) =>
      LrclibService.instance.keep(
        deezerId: track.deezerId,
        title: track.title,
        artist: track.artist,
        album: track.album,
        duration: track.duration,
      );

  /// Starts a new queue. Pass [queue] when the track belongs to an ordered
  /// list such as an album or playlist, so the following tracks play next.
  Future<void> playTrack(PlayerTrack track, {List<PlayerTrack>? queue}) async {
    // Choosing a track by hand always gives it another chance.
    _unavailable.remove(trackTextKey(track));
    // A track chosen by hand stays selected even if it fails to load.
    await _playTrack(track, preserveQueue: false, context: queue);
  }

  Future<void> _playTrack(
    PlayerTrack track, {
    required bool preserveQueue,
    bool recordHistory = true,
    List<PlayerTrack>? context,
  }) async {
    if (_sameTrack(track, _currentTrack)) {
      await togglePlay();
      return;
    }
    _userIntent++;
    final request = ++_audioRequest;
    // Keep the media session in its active state while a replacement stream is
    // resolved. Otherwise Android may demote/kill the service between tracks.
    _isResolvingTrack = true;
    notifyListeners();
    try {
      await _audioPlayer.pause();
    } catch (_) {}
    if (request != _audioRequest) return;
    if (recordHistory && _currentTrack.title.isNotEmpty) {
      _previousTracks.add(_currentTrack);
      if (_previousTracks.length > 100) {
        _previousTracks.removeAt(0);
        if (_cycleStart > 0) _cycleStart--;
      }
    }
    _currentTrack = track;
    _prefetchLyrics(track);
    _currentTrackTags = const <LastFmTag>[];
    _lastFmSimilarTracks = const <LastFmTrack>[];
    if (preserveQueue) {
      final selectedIndex = _playQueue.indexWhere(
        (item) => _sameTrack(item, track),
      );
      _playQueue = selectedIndex < 0
          ? [track]
          : _playQueue.sublist(selectedIndex);
    } else {
      _queueGeneration++;
      _replayPool.clear();
      _unavailable.clear();
      _provisional.clear();
      _manual.clear();
      _dismissed.clear();
      _cycleStart = _previousTracks.length;
      _queueContext = context == null ? null : List<PlayerTrack>.of(context);
      final start = context?.indexWhere((item) => _sameTrack(item, track)) ?? -1;
      _playQueue = [
        track,
        if (start >= 0)
          ...uniqueTracks(context!.sublist(start + 1), exclude: [track]),
      ];
      if (_shuffled && _playQueue.length > 1) {
        _orderBeforeShuffle = _playQueue.sublist(1);
        _playQueue = [track, ...List.of(_orderBeforeShuffle)..shuffle()];
      }
      if (_playQueue.length == 1) _seedQueue(track);
    }
    _progress = 0;
    _isPlaying = false;
    _hasAudioSource = false;
    _isFullTrackSource = false;
    _playbackError = null;
    notifyListeners();
    // Lyrics and history persistence are both background work. Neither may
    // hold the audio pipeline before the first audio source starts resolving.
    unawaited(_recordRecentlyPlayed(track));
    if (request != _audioRequest) return;
    // Queue discovery must not wait for potentially slow stream resolution.
    _ensureUpcoming();
    unawaited(_loadLastFmMetadata(track));
    await _startTrackPlayback(track);
  }

  int get _upcomingCount {
    final index = currentQueueIndex;
    return index < 0 ? 0 : _playQueue.length - index - 1;
  }

  PlayerTrack? get _nextInQueue => _upcomingCount > 0
      ? _playQueue[currentQueueIndex + 1]
      : null;

  /// Everything repeat-all loops over.
  List<PlayerTrack> get _repeatCycle {
    final context = _queueContext;
    if (context != null) return context;
    final start = _cycleStart.clamp(0, _previousTracks.length).toInt();
    return uniqueTracks([..._previousTracks.sublist(start), ..._playQueue]);
  }

  void _ensureUpcoming() {
    if (_repeatMode == PlaybackRepeatMode.all && _repeatCycle.length > 1) return;
    if (_confirmedUpcoming < _minUpcoming) unawaited(_refillQueue());
  }

  int get _confirmedUpcoming {
    final index = currentQueueIndex;
    if (index < 0) return 0;
    return _playQueue
        .skip(index + 1)
        .where((item) => !_provisional.contains(trackTextKey(item)))
        .length;
  }

  /// Fills the queue at once from what the phone already knows, so that Next
  /// works while the radio is still loading.
  void _seedQueue(PlayerTrack seed) {
    final List<PlayerTrack> known;
    if (debugRadioSources != null) {
      known = debugInstantTracks ?? const <PlayerTrack>[];
    } else {
      known = [
        ..._artistPool.tracks,
        ..._recommendations,
        ..._artistPool.related,
        ..._recommendationCandidates,
        ...?playlistById(favoritesPlaylistId)?.tracks,
      ];
    }
    final artist = primaryArtist(seed.artist);
    final ordered = uniqueTracks(
      known.where(_isRecommendable),
      exclude: [seed, ..._previousTracks, ..._recentlyPlayed.take(20)],
    );
    final picked = [
      ...ordered.where((item) => creditsArtist(item.artist, artist)).take(3),
      ...ordered.where((item) => !creditsArtist(item.artist, artist)),
    ].take(_instantCount).toList();
    _provisional.addAll(picked.map(trackTextKey));
    _playQueue = [..._playQueue, ...picked];
  }

  /// Extends the current queue. Only one refill runs per queue at a time.
  Future<void> _refillQueue() {
    final running = _refill;
    if (running != null && _refillGeneration == _queueGeneration) return running;
    _refillGeneration = _queueGeneration;
    final refill = _runRefill(_queueGeneration, _currentTrack);
    _refill = refill;
    unawaited(refill.whenComplete(() {
      if (identical(_refill, refill)) _refill = null;
    }));
    return refill;
  }

  Future<void> _runRefill(int generation, PlayerTrack seed) async {
    try {
      await collectRadio(
        sources: debugRadioSources?.call(seed) ?? _radioSources(seed),
        onBatch: (batch) {
          if (generation == _queueGeneration) _appendRecommendations(batch);
        },
        isSatisfied: () =>
            generation != _queueGeneration ||
            _confirmedUpcoming >= _enoughUpcoming,
        // The phone's own radio starts almost together with the server's.
        headStart: const Duration(milliseconds: 500),
      );
      if (generation != _queueGeneration || _upcomingCount > 0) return;
      // Every remote source came back empty: try locally cached metadata, then
      // allow tracks that were heard a while ago rather than going silent.
      _appendRecommendations(MusicRecommendationEngine.recommend(
        history: [seed],
        favorites: playlistById(favoritesPlaylistId)?.tracks ??
            const <PlayerTrack>[],
        candidates: [..._recommendationCandidates, ...catalog],
      ));
      if (_upcomingCount == 0 && _replayPool.isNotEmpty) {
        _appendToQueue(uniqueTracks(_replayPool, exclude: _playQueue));
      }
    } catch (_) {
      // Recommendations are optional; playback of the current track continues.
    }
  }

  void _appendRecommendations(List<PlayerTrack> batch) {
    final heard = [..._previousTracks, ..._recentlyPlayed];
    final allowed = batch
        .where((item) =>
            _isRecommendable(item) &&
            !_dismissed.contains(trackTextKey(item)))
        .toList(growable: false);
    // Real recommendations replace the stand-ins that have not started yet.
    final index = currentQueueIndex;
    final kept = [
      for (var i = 0; i < _playQueue.length; i++)
        if (i <= index || !_provisional.contains(trackTextKey(_playQueue[i])))
          _playQueue[i],
    ];
    final fresh = uniqueTracks(
      allowed,
      exclude: [_currentTrack, ...kept, ...heard],
    );
    if (fresh.isNotEmpty) {
      _playQueue = kept;
      _provisional.clear();
    }
    final justPlayed = _previousTracks.reversed.take(10).toList();
    _replayPool.addAll(uniqueTracks(
      allowed,
      exclude: [_currentTrack, ..._playQueue, ...justPlayed, ..._replayPool],
    ));
    if (fresh.isEmpty) return;
    _recommendationCandidates.addAll(
      uniqueTracks(fresh, exclude: _recommendationCandidates),
    );
    if (_recommendationCandidates.length > 120) {
      _recommendationCandidates.removeRange(
        0,
        _recommendationCandidates.length - 120,
      );
    }
    _appendToQueue(weaveFavorites(
      upcoming: index < 0 ? [_currentTrack] : _playQueue.sublist(index),
      fresh: fresh,
      favorites: uniqueTracks(
        _artistPool.tracks.where(_isRecommendable),
        exclude: [_currentTrack, ..._playQueue, ...heard],
      ),
      names: _favoriteArtists,
      seedArtist: _currentTrack.artist,
    ));
    _refreshRecommendations();
    unawaited(_cacheRecommendationCandidates());
  }

  void _appendToQueue(List<PlayerTrack> tracks) {
    if (tracks.isEmpty) return;
    final hadNext = _upcomingCount > 0;
    _playQueue = [..._playQueue, ...tracks];
    final grew = _queueGrew;
    _queueGrew = null;
    grew?.complete();
    if (!hadNext) {
      final next = _nextInQueue;
      if (next != null) _prefetchLyrics(next);
      unawaited(_prefetchNextTrack());
    }
    notifyListeners();
  }

  RadioSources _radioSources(PlayerTrack seed) {
    final id = seed.deezerId;
    final artistId = seed.deezerArtistId;
    if (FlowLyApiService.instance.isConfigured) {
      return RadioSources(
        primary: id == null ? null : () => _apiRadio(id),
        fallbacks: [
          // The phone can often reach Deezer when the server cannot.
          if (id != null) () => _deezerTrackRadio(id),
          // Search results are cached by the API, so they are always playable.
          () => _artistMix(seed),
        ],
      );
    }
    return RadioSources(
      primary: artistId == null ? null : () => _relatedArtistTracks(artistId),
      fallbacks: [
        if (id != null) () => _deezerTrackRadio(id),
      ],
    );
  }

  Future<List<PlayerTrack>> _deezerTrackRadio(int id) async {
    final rows = await DeezerService.instance
        .fetchTrackRadio(id, limit: 25)
        .timeout(const Duration(seconds: 12));
    return rows.asMap().entries.map((entry) => _fromDeezer(
      entry.value,
      recommendationAffinity:
          (1 - entry.key / rows.length).clamp(0.0, 1.0).toDouble(),
    )).toList(growable: false);
  }

  Future<List<PlayerTrack>> _apiRadio(int id) async {
    final rows = await FlowLyApiService.instance.fetchRadio(id, limit: 25);
    return rows.asMap().entries.map((entry) => _fromApiTrack(
      entry.value,
      recommendationAffinity:
          (1 - entry.key / rows.length).clamp(0.0, 1.0).toDouble(),
    )).whereType<PlayerTrack>().toList(growable: false);
  }

  /// Fallback when track radio is empty or unavailable: songs by similar
  /// artists mixed with other songs by the current one.
  Future<List<PlayerTrack>> _artistMix(PlayerTrack seed) async {
    final artist = primaryArtist(seed.artist);

    Future<List<PlayerTrack>> tracksBy(String name, int count) async {
      try {
        final rows = await FlowLyApiService.instance.searchTracks(name);
        final found = rows.map(_fromApiTrack).whereType<PlayerTrack>().toList();
        final matching = found
            .where((track) => artistMatches(track.artist, name))
            .take(count)
            .toList();
        // Names can differ by alphabet; the top hits are still the best guess.
        return matching.isEmpty ? found.take(2).toList() : matching;
      } catch (_) {
        return const <PlayerTrack>[];
      }
    }

    Future<List<String>> similarArtists() async {
      try {
        var artistId = seed.deezerArtistId;
        if (artistId == null) {
          final found =
              await DeezerService.instance.searchArtists(artist, limit: 5);
          for (final item in found) {
            if (item['id'] is num &&
                artistMatches((item['name'] ?? '').toString(), artist)) {
              artistId = (item['id'] as num).toInt();
              break;
            }
          }
        }
        if (artistId == null) return const <String>[];
        final related = await DeezerService.instance
            .fetchRelatedArtists(artistId, limit: 8);
        return related
            .map((item) => (item['name'] ?? '').toString())
            .where((name) => name.isNotEmpty)
            .take(4)
            .toList();
      } catch (_) {
        return const <String>[];
      }
    }

    final sameArtist = tracksBy(artist, 10);
    final similar = await Future.wait(
      (await similarArtists()).map((name) => tracksBy(name, 4)),
    );
    return interleaveTracks([...similar, await sameArtist]);
  }

  /// Used without the FlowLy API: top tracks of the closest related artist.
  Future<List<PlayerTrack>> _relatedArtistTracks(int artistId) async {
    final artists = await DeezerService.instance
        .fetchRelatedArtists(artistId, limit: 12)
        .timeout(const Duration(seconds: 12));
    for (final artist in artists) {
      final similarId = artist['id'];
      if (similarId is! num) continue;
      final top = await DeezerService.instance
          .fetchArtistTracks(similarId.toInt(), limit: 50)
          .timeout(const Duration(seconds: 12));
      return top.asMap().entries.map((entry) => _fromDeezer(
        entry.value,
        recommendationAffinity:
            (1 - entry.key / top.length).clamp(0.0, 1.0).toDouble(),
      )).toList(growable: false);
    }
    return const <PlayerTrack>[];
  }

  Future<void> _loadLastFmMetadata(PlayerTrack track) async {
    if (!LastFmService.instance.isConfigured) return;
    try {
      final results = await Future.wait([
        LastFmService.instance.trackTags(track.artist, track.title, deezerId: track.deezerId),
        LastFmService.instance.similarTracks(track.artist, track.title, deezerId: track.deezerId),
      ]);
      if (!_sameTrack(_currentTrack, track)) return;
      _currentTrackTags = results[0] as List<LastFmTag>;
      _lastFmSimilarTracks = results[1] as List<LastFmTrack>;
      notifyListeners();
    } catch (_) {
      // Last.fm metadata is optional; playback must remain unaffected.
    }
  }

  PlayerTrack _fromDeezer(
    DeezerTrackData item, {
    double recommendationAffinity = 0,
  }) => PlayerTrack(
    title: item.title,
    artist: item.artist,
    album: item.album,
    color: const Color(0xFF343943),
    icon: Icons.music_note_rounded,
    duration: Duration(seconds: item.durationSeconds),
    imageUrl: item.albumCoverUrl.isEmpty ? null : item.albumCoverUrl,
    deezerId: item.id,
    previewUrl: item.previewUrl.isEmpty ? null : item.previewUrl,
    deezerLink: item.link,
    artistImageUrl: item.artistImageUrl.isEmpty ? null : item.artistImageUrl,
    deezerArtistId: item.artistId,
    deezerAlbumId: item.albumId,
    albumTrackCount: item.albumTrackCount,
    recommendationAffinity: recommendationAffinity,
  );

  PlayerTrack? _fromApiTrack(
    Map<String, dynamic> item, {
    double recommendationAffinity = 0,
  }) {
    final artist = item['artist'] is Map
        ? item['artist'] as Map
        : const <String, dynamic>{};
    final album = item['album'] is Map
        ? item['album'] as Map
        : const <String, dynamic>{};
    final id = item['id'];
    final title = (item['title'] ?? '').toString().trim();
    final artistName = (artist['name'] ?? '').toString().trim();
    if (id is! num || title.isEmpty || artistName.isEmpty) return null;
    final duration = item['duration'];
    final cover = (album['cover_xl'] ?? album['cover_big'] ?? album['cover_medium'] ?? '').toString();
    final artistImage = (artist['picture_xl'] ?? artist['picture_big'] ?? '').toString();
    final preview = (item['preview'] ?? '').toString();
    return PlayerTrack(
      title: title,
      artist: artistName,
      album: (album['title'] ?? '').toString(),
      color: const Color(0xFF343943),
      icon: Icons.music_note_rounded,
      duration: Duration(seconds: duration is num ? duration.toInt() : 0),
      imageUrl: cover.isEmpty ? null : highResCover(cover),
      previewUrl: preview.isEmpty ? null : preview,
      deezerId: id.toInt(),
      deezerLink: item['link']?.toString(),
      artistImageUrl: artistImage.isEmpty ? null : artistImage,
      deezerArtistId: artist['id'] is num ? (artist['id'] as num).toInt() : null,
      deezerAlbumId: album['id'] is num ? (album['id'] as num).toInt() : null,
      albumTrackCount: album['nb_tracks'] is num ? (album['nb_tracks'] as num).toInt() : null,
      recommendationAffinity: recommendationAffinity,
    );
  }

  Future<void> _initializeRecommendationBackend() async {
    if (!FlowLyApiService.instance.isConfigured) return;
    try {
      await FlowLyApiService.instance.initializeAnonymous();
      // Upload the event backlog separately; it must not sit in front of the
      // first recommendations request during startup.
      unawaited(
        FlowLyApiService.instance.flushEvents().catchError((Object _) {}),
      );
      await _loadRemoteRecommendations();
    } catch (_) {
      // Local and provider-radio recommendations remain available offline.
    }
  }

  Future<void> _loadRemoteRecommendations() async {
    if (!FlowLyApiService.instance.isConfigured) return;

    var rows = <Map<String, dynamic>>[];
    try {
      rows = await FlowLyApiService.instance
          .fetchRecommendationFeed(limit: 40)
          .timeout(const Duration(seconds: 20));
    } catch (_) {
      // A failed personal feed must not suppress the discovery fallback.
    }

    // New/anonymous profiles may have no personal feed yet. Also use this
    // endpoint when the personalized route is unavailable, not only on [].
    if (rows.isEmpty) {
      try {
        rows = await FlowLyApiService.instance
            .fetchDiscoverFeed(limit: 40)
            .timeout(const Duration(seconds: 20));
      } catch (_) {
        // Local provider-radio candidates remain available.
      }
    }
    if (rows.isEmpty) return;

    final mapped = rows.asMap().entries.map((entry) =>
      _fromApiTrack(entry.value, recommendationAffinity:
        (1 - entry.key / rows.length).clamp(0.0, 1.0).toDouble())
    ).whereType<PlayerTrack>().toList(growable: false);
    if (mapped.isEmpty) return;
    _recommendationCandidates
      ..clear()
      ..addAll(mapped.take(120));
    _refreshRecommendations();
    notifyListeners();
    unawaited(_cacheRecommendationCandidates());
  }

  Future<void> _playNextFromQueue({bool automatic = false}) async {
    if (_currentTrack.title.isEmpty) return;
    var next = _nextInQueue;

    // Repeat-all wraps the existing queue instead of requesting more radio.
    if (next == null && _repeatMode == PlaybackRepeatMode.all) {
      final cycle = _repeatCycle
          .where((item) => !_unavailable.contains(trackTextKey(item)))
          .toList();
      if (cycle.length > 1) {
        _playQueue = List<PlayerTrack>.of(cycle);
        if (_sameTrack(cycle.first, _currentTrack)) {
          await _restartCurrent();
          return;
        }
        _cycleStart = _previousTracks.length + 1;
        await _playTrack(cycle.first, preserveQueue: true);
        return;
      }
    }

    if (next == null) {
      next = await _waitForNext();
      if (next == null) return;
    }

    // A track that never started does not belong in the history.
    final target = next;
    await _playTrack(target, preserveQueue: true);
    await _skipUnavailable(target);
  }

  /// Everything saved on the phone: chosen by hand or stocked for offline.
  List<PlayerTrack> get savedTracks => [
        ...?playlistById(downloadsPlaylistId)?.tracks,
        ...?playlistById(offlinePlaylistId)?.tracks,
      ];

  List<PlayerTrack> get _downloadedTracks => [
        for (final item in savedTracks)
          if (item.localAudioPath != null) item,
      ];

  Future<void> removeDownload(PlayerTrack track) async {
    await removeTrackFromPlaylist(downloadsPlaylistId, track);
    await removeTrackFromPlaylist(offlinePlaylistId, track);
  }

  /// Without a network the queue continues with downloaded tracks.
  Future<void> _playDownloadedInstead(PlayerTrack failed) async {
    var offline = uniqueTracks(
      _downloadedTracks,
      exclude: [failed, ..._previousTracks.reversed.take(20)],
    );
    if (offline.isEmpty) {
      offline = uniqueTracks(_downloadedTracks, exclude: [failed]);
    }
    if (offline.isEmpty) return;
    _playQueue = [failed, ...offline];
    await _playTrack(offline.first, preserveQueue: true, recordHistory: false);
  }

  /// Moves on while no source can play [track]. Offline errors stop here, so
  /// that the queue is not thrown away.
  Future<void> _skipUnavailable(PlayerTrack track) async {
    // With no stream source at all, the fault is not in the track.
    if (debugStartPlayback == null && !FlowLyApiService.instance.isConfigured) {
      return;
    }
    var failed = track;
    for (var skipped = 0; skipped < _maxSkips; skipped++) {
      final error = _playbackError;
      if (!_sameTrack(_currentTrack, failed) ||
          _hasAudioSource ||
          _isResolvingTrack ||
          error == null) {
        return;
      }
      if (isNetworkError(error)) {
        await _playDownloadedInstead(failed);
        return;
      }
      _unavailable.add(trackTextKey(failed));
      _playQueue = [
        for (final item in _playQueue)
          if (_sameTrack(item, failed) ||
              !_unavailable.contains(trackTextKey(item)))
            item,
      ];
      final next = _nextInQueue ?? await _waitForNext();
      if (next == null) return;
      await _playTrack(next, preserveQueue: true, recordHistory: false);
      failed = next;
    }
  }

  /// Waits for recommendations at the end of the queue, retrying after
  /// temporary errors. Returns null if the user acted or nothing was found.
  Future<PlayerTrack?> _waitForNext() async {
    final intent = _userIntent;
    if (_waitingIntent == intent) return null;
    _waitingIntent = intent;
    if (!_isPlaying) {
      _isResolvingTrack = true;
      notifyListeners();
    }
    try {
      for (var attempt = 0; attempt < 3; attempt++) {
        if (attempt > 0) await Future<void>.delayed(retryDelay * attempt);
        if (intent != _userIntent) return null;
        if (_nextInQueue == null) {
          final grew = (_queueGrew ??= Completer<void>()).future;
          await Future.any<void>([_refillQueue(), grew]);
        }
        if (intent != _userIntent) return null;
        final next = _nextInQueue;
        if (next != null) return next;
      }
      if (!_isPlaying) {
        _isResolvingTrack = false;
        _progress = 1;
        _playbackError =
            'Не удалось подобрать следующий трек. Нажмите «Вперёд», чтобы повторить.';
        notifyListeners();
      }
      return null;
    } finally {
      if (_waitingIntent == intent) _waitingIntent = -1;
    }
  }

  String? _takePrefetchedAudioFile(PlayerTrack track) {
    final cached = _prefetchedAudioFiles.remove(_downloadKey(track));
    if (cached == null ||
        DateTime.now().difference(cached.cachedAt) >
            const Duration(minutes: 4)) {
      if (cached != null) {
        unawaited(() async {
          try {
            final file = File(cached.path);
            if (await file.exists()) await file.delete();
          } catch (_) {}
        }());
      }
      return null;
    }
    _streamResolvedAt = DateTime.now();
    return cached.path;
  }

  Future<void> _prefetchNextTrack() async {
    if (!FlowLyApiService.instance.isConfigured || _playQueue.isEmpty) return;
    final current = _currentTrack;
    final currentIndex = _playQueue.indexWhere(
      (item) => _sameTrack(item, current),
    );
    final nextIndex = currentIndex + 1;
    if (currentIndex < 0 || nextIndex >= _playQueue.length) return;

    final next = _playQueue[nextIndex];
    if ((next.deezerId == null && next.videoId == null) ||
        next.localAudioPath != null) {
      return;
    }
    // Saving traffic: do not buffer a track that may be skipped.
    if (PlaybackSettings.instance.dataSaver &&
        await PlaybackSettings.instance.isMetered() == true) {
      return;
    }
    final downloaded = _downloadedTracks.any((item) => _sameTrack(item, next));
    if (downloaded) return;

    final key = _downloadKey(next);
    final cached = _prefetchedAudioFiles[key];
    if (cached != null &&
        DateTime.now().difference(cached.cachedAt) <
            const Duration(minutes: 4) &&
        await File(cached.path).exists()) {
      return;
    }
    if (!_prefetchingTracks.add(key)) return;

    final client = http.Client();
    File? partialFile;
    var completed = false;
    try {
      // Resolve and buffer the next track into temporary cache, not the
      // user's Downloads playlist. The file is promoted to the active player
      // when the user advances to that track.
      final videoId = await _videoIdCandidates(next).first;
      if (!_sameTrack(_currentTrack, current) || videoId.contains(':')) return;
      final stream =
          await NewPipeStreamService.instance.resolveAudioStream(videoId);
      if (!_sameTrack(_currentTrack, current)) return;

      final temporaryRoot = await getTemporaryDirectory();
      final cacheDirectory = Directory(
        '${temporaryRoot.path}/flowly-prefetch',
      );
      await cacheDirectory.create(recursive: true);
      final extension = stream.extension.replaceAll(
        RegExp(r'[^a-zA-Z0-9]'),
        '',
      );
      partialFile = File(
        '${cacheDirectory.path}/$key.${extension.isEmpty ? 'audio' : extension}.part',
      );
      final request = http.Request('GET', Uri.parse(stream.url))
        ..headers['Accept'] = '*/*'
        ..headers['User-Agent'] = 'FlowLy/0.1.0 (Android)';
      final response = await client.send(request);
      if (response.statusCode != 200) {
        throw HttpException('Prefetch HTTP ${response.statusCode}.');
      }
      const maxPrefetchBytes = 64 * 1024 * 1024;
      final total = response.contentLength;
      if (total != null && total > maxPrefetchBytes) return;

      var received = 0;
      final sink = partialFile.openWrite();
      try {
        await for (final chunk in response.stream.timeout(const Duration(seconds: 30))) {
          if (!_sameTrack(_currentTrack, current)) return;
          received += chunk.length;
          if (received > maxPrefetchBytes) {
            throw StateError('Prefetched audio exceeds the cache limit.');
          }
          sink.add(chunk);
        }
        await sink.flush();
      } finally {
        await sink.close();
      }
      if (total != null && received != total) {
        throw HttpException('Prefetch was incomplete ($received of $total bytes).');
      }
      if (!_sameTrack(_currentTrack, current)) return;
      final latestCurrentIndex = _playQueue.indexWhere(
        (item) => _sameTrack(item, current),
      );
      if (latestCurrentIndex < 0 ||
          latestCurrentIndex + 1 >= _playQueue.length ||
          !_sameTrack(_playQueue[latestCurrentIndex + 1], next)) {
        return;
      }

      final finalFile = File(
        '${cacheDirectory.path}/$key.${extension.isEmpty ? 'audio' : extension}',
      );
      if (await finalFile.exists()) await finalFile.delete();
      await partialFile.rename(finalFile.path);
      partialFile = null;
      _prefetchedAudioFiles[key] = (
        path: finalFile.path,
        cachedAt: DateTime.now(),
      );
      completed = true;

      // Keep the cache bounded to the next track only.
      for (final entry in _prefetchedAudioFiles.entries.toList()) {
        if (entry.key == key) continue;
        _prefetchedAudioFiles.remove(entry.key);
        try {
          final file = File(entry.value.path);
          if (await file.exists()) await file.delete();
        } catch (_) {}
      }
    } catch (_) {
      // Prefetch is opportunistic; normal playback remains the fallback.
    } finally {
      if (!completed && partialFile != null) {
        try {
          if (await partialFile.exists()) await partialFile.delete();
        } catch (_) {}
      }
      client.close();
      _prefetchingTracks.remove(key);
    }
  }

  String _downloadKey(PlayerTrack track) =>
      track.deezerId?.toString() ??
      track.videoId ??
      '${track.title}|${track.artist}';

  bool isDownloadInProgress(PlayerTrack track) =>
      _activeDownloads.containsKey(_downloadKey(track));

  Future<void> cancelDownload(PlayerTrack track) async {
    final client = _activeDownloads.remove(_downloadKey(track));
    client?.close();
  }

  Future<PlayerTrack> _cacheTrackArtwork(PlayerTrack track) async {
    if (track.localArtworkPath != null && await File(track.localArtworkPath!).exists()) return track;
    final url = track.imageUrl;
    if (url == null || url.isEmpty) return track;
    try {
      final response = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 20));
      if (response.statusCode != 200 || response.bodyBytes.isEmpty) return track;
      final root = await getApplicationSupportDirectory();
      final directory = Directory('${root.path}/FlowLy/artwork');
      await directory.create(recursive: true);
      final name = track.deezerId?.toString() ??
          track.videoId ??
          Uri.encodeComponent('${track.artist}_${track.title}').replaceAll('/', '_');
      final file = File('${directory.path}/$name.jpg');
      await file.writeAsBytes(response.bodyBytes, flush: true);
      return track.copyWith(localArtworkPath: file.path);
    } catch (_) {
      return track;
    }
  }

  /// Downloads a full audio stream to app-private storage for offline playback.
  /// This requires an API-matched YouTube video ID; Deezer previews are never
  /// presented as full offline downloads.
  /// Bumped whenever a shown download percentage changes.
  final ValueNotifier<int> downloadRevision = ValueNotifier<int>(0);
  final Map<String, double> _trackProgress = {};
  final Map<String, ({int done, int total, String? current})> _batches = {};

  /// 0..1 while the track is downloading, otherwise null.
  double? downloadProgressOf(PlayerTrack track) =>
      _trackProgress[_downloadKey(track)];

  /// 0..1 while the batch (a playlist) is downloading, otherwise null.
  double? batchProgressOf(String batchId) {
    final batch = _batches[batchId];
    if (batch == null || batch.total == 0) return null;
    final current = _trackProgress[batch.current] ?? 0;
    return ((batch.done + current) / batch.total).clamp(0.0, 1.0).toDouble();
  }

  void _setTrackProgress(String key, double? value) {
    final before = _trackProgress[key];
    if (value == null) {
      if (_trackProgress.remove(key) != null) downloadRevision.value++;
      return;
    }
    _trackProgress[key] = value;
    if (before == null || (before * 100).floor() != (value * 100).floor()) {
      downloadRevision.value++;
    }
  }

  Future<String> downloadTrack(
    PlayerTrack track, {
    void Function(int received, int? total)? onProgress,
    String playlistId = downloadsPlaylistId,
  }) async {
    final id = track.deezerId;
    final videoId = track.videoId;
    if (id == null && videoId == null) {
      throw StateError('Для офлайн-загрузки у трека отсутствует источник.');
    }
    final key = _downloadKey(track);
    if (_activeDownloads.containsKey(key)) {
      throw StateError('Загрузка этого трека уже выполняется.');
    }
    final client = http.Client();
    _activeDownloads[key] = client;
    _setTrackProgress(key, 0);
    File? partialFile;
    try {
      ResolvedAudioStream? resolved;
      await openFirstPlayable(
        _videoIdCandidates(track),
        (candidate) async {
          if (candidate.contains(':')) throw StateError('not downloadable');
          resolved = await NewPipeStreamService.instance
              .resolveAudioStream(candidate);
        },
        isCancelled: () => !_activeDownloads.containsKey(key),
      );
      final stream = resolved;
      if (stream == null) throw StateError('Загрузка отменена.');
      if (!_activeDownloads.containsKey(key)) {
        throw StateError('Загрузка отменена.');
      }
      final root = await getApplicationSupportDirectory();
      final directory = Directory('${root.path}/FlowLy/downloads');
      await directory.create(recursive: true);
      final safeId = id?.toString() ?? 'yt_$videoId';
      final destination = File('${directory.path}/$safeId.${stream.extension}');
      partialFile = File('${directory.path}/$safeId.${DateTime.now().microsecondsSinceEpoch}.${stream.extension}.part');
      final request = http.Request('GET', Uri.parse(stream.url));
      request.headers['Accept'] = '*/*';
      request.headers['User-Agent'] = 'FlowLy/0.1.0 (Android)';
      final response = await client.send(request);
      if (response.statusCode != 200) {
        throw HttpException('Источник аудио вернул HTTP ${response.statusCode}.');
      }
      final total = response.contentLength;
      var received = 0;
      final sink = partialFile.openWrite();
      try {
        await for (final chunk in response.stream) {
          if (!_activeDownloads.containsKey(key)) {
            throw StateError('Загрузка отменена.');
          }
          sink.add(chunk);
          received += chunk.length;
          onProgress?.call(received, total);
          if (total != null && total > 0) {
            _setTrackProgress(key, received / total);
          }
        }
        await sink.flush();
      } finally {
        await sink.close();
      }
      if (!_activeDownloads.containsKey(key)) {
        throw StateError('Загрузка отменена.');
      }
      if (received == 0 || (total != null && received != total)) {
        throw HttpException('Загрузка аудио завершилась не полностью ($received из ${total ?? 0} байт).');
      }
      if (await destination.exists()) await destination.delete();
      await partialFile.rename(destination.path);
      final downloadsIndex = _playlists.indexWhere(
        (playlist) => playlist.id == playlistId,
      );
      if (downloadsIndex >= 0) {
        final downloads = _playlists[downloadsIndex];
        final tracks = [...downloads.tracks];
        final existingIndex = tracks.indexWhere((item) => _sameTrack(item, track));
        final withArtwork = await _cacheTrackArtwork(track);
        final downloaded = withArtwork.copyWith(localAudioPath: destination.path);
        if (existingIndex >= 0) {
          tracks[existingIndex] = downloaded;
        } else {
          tracks.add(downloaded);
        }
        final updated = [..._playlists];
        updated[downloadsIndex] = downloads.copyWith(tracks: tracks);
        _playlists = updated;
        notifyListeners();
        await _persistPlaylists();
      }
      unawaited(_keepLyrics(track));
      return destination.path;
    } catch (_) {
      if (partialFile != null) {
        try { if (await partialFile.exists()) await partialFile.delete(); } catch (_) {}
      }
      rethrow;
    } finally {
      if (identical(_activeDownloads[key], client)) {
        _activeDownloads.remove(key);
      }
      if (!_activeDownloads.containsKey(key)) _setTrackProgress(key, null);
      client.close();
    }
  }

  /// Downloads tracks one by one so a single unavailable source does not abort the batch.
  Future<List<String>> downloadTracks(
    Iterable<PlayerTrack> tracks, {
    String? batchId,
  }) async {
    final failures = <String>[];
    if (batchId != null && _batches.containsKey(batchId)) return failures;
    final list = tracks.toList();
    var done = 0;
    void report(PlayerTrack? current) {
      if (batchId == null) return;
      _batches[batchId] = (
        done: done,
        total: list.length,
        current: current == null ? null : _downloadKey(current),
      );
      downloadRevision.value++;
    }

    for (final track in list) {
      report(track);
      if (_activeDownloads.containsKey(_downloadKey(track))) {
        done++;
        continue;
      }
      final existing = playlistById(downloadsPlaylistId)?.tracks
          .where((item) => _sameTrack(item, track))
          .cast<PlayerTrack?>()
          .firstWhere((item) => item != null, orElse: () => null);
      if (existing?.localAudioPath != null && await File(existing!.localAudioPath!).exists()) {
        done++;
        continue;
      }
      try {
        await downloadTrack(track);
      } catch (error) {
        failures.add('${track.title}: $error');
      }
      done++;
    }
    if (batchId != null) {
      _batches.remove(batchId);
      downloadRevision.value++;
    }
    return failures;
  }

  static const int offlineBatch = 30;

  /// Keeps [offlineBatch] recommendations saved while on Wi-Fi, if enabled.
  Future<void> topUpOffline() async {
    final settings = PlaybackSettings.instance;
    await settings.load();
    if (!settings.autoOffline || await settings.isMetered() != false) return;
    final have = playlistById(offlinePlaylistId)?.tracks.length ?? 0;
    if (have < offlineBatch) {
      await downloadRecommendations(count: offlineBatch - have);
    }
  }

  Future<int> downloadedBytes() async {
    var total = 0;
    for (final path
        in savedTracks.map((track) => track.localAudioPath).toSet()) {
      if (path == null) continue;
      try {
        total += await File(path).length();
      } catch (_) {
        // A missing file takes no space.
      }
    }
    return total;
  }

  Future<void> removeAllDownloads({bool offlineOnly = false}) async {
    cancelOfflineDownload();
    for (final id in [
      offlinePlaylistId,
      if (!offlineOnly) downloadsPlaylistId,
    ]) {
      for (final track in [...?playlistById(id)?.tracks]) {
        await removeTrackFromPlaylist(id, track);
      }
    }
  }
  bool _savingOffline = false;
  String? _offlineStatus;

  bool get isSavingOffline => _savingOffline;
  String? get offlineStatus => _offlineStatus;

  void cancelOfflineDownload() => _savingOffline = false;

  /// Downloads recommendations ahead of time into "Downloads".
  Future<void> downloadRecommendations({int count = offlineBatch}) async {
    if (_savingOffline) return;
    _savingOffline = true;
    _offlineStatus = 'Подбираем треки…';
    notifyListeners();
    final candidates = uniqueTracks(
      [
        ..._recommendations,
        ..._artistPool.tracks,
        ..._recommendationCandidates,
        ..._artistPool.related,
      ].where((item) => item.deezerId != null && _isRecommendable(item)),
      exclude: _downloadedTracks,
    );
    var saved = 0;
    var networkFailures = 0;
    for (final track in candidates) {
      if (!_savingOffline || saved >= count || networkFailures >= 3) break;
      _offlineStatus = 'Скачано $saved из $count · нажмите, чтобы остановить';
      notifyListeners();
      try {
        await downloadTrack(track, playlistId: offlinePlaylistId);
        saved++;
        networkFailures = 0;
      } catch (error) {
        if (isNetworkError(error.toString())) networkFailures++;
      }
    }
    _savingOffline = false;
    _offlineStatus = saved == 0
        ? 'Ничего не скачано. Проверьте сеть и повторите.'
        : 'Скачано $saved. Ищите их в «Офлайн-рекомендациях».';
    notifyListeners();
  }

  Future<void> _applyAudioSource(
    int request,
    Future<void> Function() apply,
  ) async {
    final previous = _sourceChangeQueue;
    final completer = Completer<void>();
    _sourceChangeQueue = completer.future;
    try {
      await previous;
      if (request != _audioRequest) return;
      await apply();
    } finally {
      completer.complete();
    }
  }

  /// Finds the same song on YouTube Music when the API cannot resolve a Deezer
  /// ID (for example while Deezer refuses requests from the server).
  Future<List<String>> _findVideoIds(PlayerTrack track) async {
    final matches = <String>[];
    // Some songs are only found by their name alone.
    for (final query in [
      '${primaryArtist(track.artist)} ${track.title}',
      track.title,
    ]) {
      try {
        final rows = await FlowLyApiService.instance
            .searchTracks(query)
            .timeout(const Duration(seconds: 12));
        for (final row in rows) {
          final videoId = row['videoId']?.toString() ?? '';
          final found = _fromApiTrack(row);
          if (found == null || videoId.length != 11) continue;
          if (isSameRecording(
            title: found.title,
            artist: found.artist,
            duration: found.duration,
            wantedTitle: track.title,
            wantedArtist: track.artist,
            wantedDuration: track.duration,
          )) {
            matches.add(videoId);
          }
        }
      } catch (_) {
        // Report the original stream error instead.
      }
      if (matches.isNotEmpty) break;
    }
    return matches;
  }

  Future<List<String>> _searchOnPhone(PlayerTrack track) async {
    try {
      final rows = await NewPipeStreamService.instance
          .searchMusic('${primaryArtist(track.artist)} ${track.title}');
      return [
        for (final row in rows)
          if (row.videoId.length == 11 &&
              isSameRecording(
                title: row.title,
                artist: youtubeEntry('', row.uploader).artist,
                duration: Duration(seconds: row.duration),
                wantedTitle: track.title,
                wantedArtist: track.artist,
                wantedDuration: track.duration,
              ))
            row.videoId,
      ].take(3).toList();
    } catch (_) {
      return const [];
    }
  }

  /// A source that stopped working is replaced inside the playlists; the track
  /// itself, its place and its name stay as they were.
  Future<void> _rememberSource(PlayerTrack track, String videoId) async {
    if (track.videoId == null || track.videoId == videoId) return;
    if (videoId.length != 11) return;
    PlayerTrack replaced(PlayerTrack item) => item.videoId == track.videoId
        ? item.copyWith(videoId: videoId)
        : item;
    // The playing and queued copies too, or the heart and the queue would no
    // longer recognise the track.
    _currentTrack = replaced(_currentTrack);
    _playQueue = [for (final item in _playQueue) replaced(item)];
    var changed = false;
    _playlists = [
      for (final playlist in _playlists)
        playlist.copyWith(tracks: [
          for (final item in playlist.tracks)
            if (item.videoId == track.videoId)
              () {
                changed = true;
                return item.copyWith(videoId: videoId);
              }()
            else
              item,
        ]),
    ];
    if (changed) await _persistPlaylists();
  }

  Future<void> _startTrackPlayback(PlayerTrack track) async {
    final startOverride = debugStartPlayback;
    if (startOverride != null) {
      _playbackError = await startOverride(track);
      _isResolvingTrack = false;
      notifyListeners();
      return;
    }
    if (!_isResolvingTrack) {
      _isResolvingTrack = true;
      notifyListeners();
    }
    final request = ++_audioRequest;
    final downloadedTrack = _downloadedTracks
        .where((item) => _sameTrack(item, track))
        .cast<PlayerTrack?>().firstWhere((item) => item != null, orElse: () => null);
    final localPath = downloadedTrack?.localAudioPath ?? track.localAudioPath;
    if (localPath != null) {
      try {
        final localFile = File(localPath);
        if (await localFile.exists()) {
          await _applyAudioSource(request, () => _audioPlayer.setFilePath(localPath));
          if (request != _audioRequest) return;
          _isFullTrackSource = true;
          _hasAudioSource = true;
          _playbackError = null;
          notifyListeners();
          _audioPlayer.play().catchError((Object error) {
            if (request != _audioRequest) return;
            _playbackError = error.toString();
            _isResolvingTrack = false;
            _isPlaying = false;
            notifyListeners();
          });
          return;
        }
      } catch (_) {
        // Fall through to online resolution if the local copy is unreadable.
      }
    }

    final prefetchedPath = _takePrefetchedAudioFile(track);
    if (prefetchedPath != null && await File(prefetchedPath).exists()) {
      try {
        await _applyAudioSource(
          request,
          () => _audioPlayer.setFilePath(prefetchedPath),
        );
        if (request != _audioRequest) return;
        _isFullTrackSource = true;
        _hasAudioSource = true;
        _playbackError = null;
        notifyListeners();
        _audioPlayer.play().catchError((Object error) {
          if (request != _audioRequest) return;
          _playbackError = error.toString();
          _isResolvingTrack = false;
          _isPlaying = false;
          notifyListeners();
        });
        return;
      } catch (_) {
        // The temporary cache may have been evicted; resolve the stream again.
      }
    }

    if (track.videoId != null ||
        (track.deezerId != null && FlowLyApiService.instance.isConfigured)) {
      try {
        // A source counts only once the player has really opened its stream.
        await openFirstPlayable(
          _videoIdCandidates(track),
          (candidate) async {
            final url = await _streamUrlFor(candidate);
            if (request != _audioRequest) return;
            _streamResolvedAt = DateTime.now();
            await _applyAudioSource(
              request,
              () => _audioPlayer.setUrl(url),
            );
            if (request == _audioRequest) {
              unawaited(_rememberSource(track, candidate));
            }
          },
          isCancelled: () => request != _audioRequest,
          maxAttempts: 4,
        );
        if (request != _audioRequest) return;
      } catch (error) {
        if (request != _audioRequest) return;
        // Never silently downgrade a full-track request to Deezer's 30-second
        // preview. Surface the source error instead of cutting the song short.
        _failPlayback('Не удалось получить полный аудиопоток: $error');
        return;
      }
    } else {
      _failPlayback('Не удалось получить полный аудиопоток для этого трека.');
      return;
    }
    _isFullTrackSource = true;
    _hasAudioSource = true;
    _playbackError = null;
    notifyListeners();
    // The active source is ready, so resolve the following track in the
    // background without downloading it to storage.
    unawaited(_prefetchNextTrack());
    _audioPlayer.play().catchError((Object error) {
      if (request != _audioRequest) return;
      _playbackError = error.toString();
      _isResolvingTrack = false;
      _isPlaying = false;
      notifyListeners();
    });
  }

  void _failPlayback(String message) {
    _playbackError = message;
    _isResolvingTrack = false;
    _isPlaying = false;
    _hasAudioSource = false;
    _isFullTrackSource = false;
    notifyListeners();
  }

  /// Candidates are YouTube video IDs or "provider:id".
  Future<String> _streamUrlFor(String candidate) async {
    for (final provider in _backupProviders) {
      final prefix = '${provider.name}:';
      if (candidate.startsWith(prefix)) {
        return provider.streamUrl(candidate.substring(prefix.length));
      }
    }
    return NewPipeStreamService.instance.resolveAudioUrl(candidate);
  }

  /// The server's match first, then other exact matches from search.
  Stream<String> _videoIdCandidates(PlayerTrack track) async* {
    Object? failure;
    if (track.videoId != null) yield track.videoId!;
    final deezerId = track.deezerId;
    if (deezerId != null) {
      try {
        yield await FlowLyApiService.instance.resolveYouTubeVideoId(deezerId);
      } catch (error) {
        failure = error;
      }
    }
    final matches = await _findVideoIds(track);
    for (final videoId in matches) {
      yield videoId;
    }
    var found = matches.isNotEmpty;
    // The phone's own YouTube Music search works while the server sleeps.
    for (final videoId in await _searchOnPhone(track)) {
      if (videoId == track.videoId || matches.contains(videoId)) continue;
      found = true;
      yield videoId;
    }
    final query = TrackQuery(
      title: track.title,
      artist: track.artist,
      duration: track.duration,
    );
    for (final provider in _backupProviders) {
      if (!provider.isEnabled) continue;
      for (final id in await provider.find(query)) {
        found = true;
        yield '${provider.name}:$id';
      }
    }
    if (failure != null && !found) throw failure;
  }

  Future<void> _refreshStreamAfterError() async {
    if (_refreshingStream ||
        !_isFullTrackSource ||
        (_currentTrack.deezerId == null && _currentTrack.videoId == null)) {
      return;
    }
    final downloaded = _downloadedTracks
        .where((item) => _sameTrack(item, _currentTrack))
        .cast<PlayerTrack?>()
        .firstWhere((item) => item != null, orElse: () => null);
    if (downloaded?.localAudioPath != null ||
        _currentTrack.localAudioPath != null) {
      return;
    }

    _refreshingStream = true;
    _isResolvingTrack = true;
    notifyListeners();
    final request = ++_audioRequest;
    final resumeAt = _audioPlayer.position;
    try {
      final videoId = _currentTrack.videoId ??
          await FlowLyApiService.instance
              .resolveYouTubeVideoId(_currentTrack.deezerId!, refresh: true);
      if (request != _audioRequest) return;
      final url = await NewPipeStreamService.instance.resolveAudioUrl(videoId);
      if (request != _audioRequest) return;
      await _applyAudioSource(
        request,
        () => _audioPlayer.setUrl(url, initialPosition: resumeAt),
      );
      if (request != _audioRequest) return;
      _streamResolvedAt = DateTime.now();
      _hasAudioSource = true;
      _playbackError = null;
      await _audioPlayer.play();
    } catch (error) {
      if (request != _audioRequest) return;
      _isResolvingTrack = false;
      _playbackError = 'Не удалось обновить аудиопоток: $error';
      _isPlaying = false;
      notifyListeners();
    } finally {
      _refreshingStream = false;
    }
  }

  Future<void> pausePlayback() async {
    if (!_isPlaying && !_isResolvingTrack) return;
    final wasResolving = _isResolvingTrack;
    _userIntent++;
    _isResolvingTrack = false;
    if (wasResolving) _audioRequest++;
    notifyListeners();
    try {
      await _audioPlayer.pause();
    } catch (error) {
      _playbackError = error.toString();
      _isPlaying = false;
      notifyListeners();
    }
  }

  Future<void> togglePlay() async {
    try {
      if (_isPlaying || _isResolvingTrack) {
        final wasResolving = _isResolvingTrack;
        _userIntent++;
        _isResolvingTrack = false;
        if (wasResolving) _audioRequest++;
        notifyListeners();
        await _audioPlayer.pause();
        return;
      }
      if (_hasAudioSource &&
          _isFullTrackSource &&
          _currentTrack.localAudioPath == null &&
          _streamResolvedAt != null &&
          DateTime.now().difference(_streamResolvedAt!) > const Duration(hours: 5)) {
        await _startTrackPlayback(_currentTrack);
        return;
      }
      if (_hasAudioSource) {
        if (_audioPlayer.playerState.processingState == ProcessingState.completed) {
          if (_currentTrack.deezerId != null) {
            unawaited(FlowLyApiService.instance.recordEvent(
              deezerId: _currentTrack.deezerId!,
              eventType: 'repeat',
            ));
          }
          await _audioPlayer.seek(Duration.zero);
        }
        _audioPlayer.play().catchError((Object error) {
          _playbackError = error.toString();
          _isPlaying = false;
          notifyListeners();
        });
        return;
      }
      await _startTrackPlayback(_currentTrack);
    } catch (error) {
      _isResolvingTrack = false;
      _playbackError = error.toString();
      _isPlaying = false;
      notifyListeners();
    }
  }

  void toggleFavorite() {
    if (isFavorite) {
      unawaited(removeTrackFromPlaylist(favoritesPlaylistId, _currentTrack));
    } else {
      unawaited(addTrackToPlaylist(favoritesPlaylistId, _currentTrack));
    }
  }

  void dislikeTrack(PlayerTrack track) {
    _disliked.add(trackTextKey(track));
    _replayPool.removeWhere((item) => _sameTrack(item, track));
    unawaited(SharedPreferences.getInstance().then((preferences) =>
        preferences.setStringList(_dislikedKey, _disliked.toList())));
    final id = track.deezerId;
    if (id == null) return;
    unawaited(FlowLyApiService.instance.recordEvent(
      deezerId: id,
      eventType: 'dislike',
    ));
    _recommendationCandidates.removeWhere((item) => _sameTrack(item, track));
    _refreshRecommendations();
    notifyListeners();
  }

  bool get isResolvingTrack => _isResolvingTrack;

  void seekTo(Duration target) {
    if (_hasAudioSource) unawaited(_audioPlayer.seek(target));
  }

  /// A track as sent to other phones: without paths on this one.
  Map<String, Object?> trackToShared(PlayerTrack track) => _trackToJson(track)
    ..remove('localAudioPath')
    ..remove('localArtworkPath')
    ..remove('recommendationAffinity')
    ..removeWhere((_, value) => value == null);

  PlayerTrack? trackFromShared(Map<dynamic, dynamic>? raw) => raw == null
      ? null
      : _trackFromJson(Map<dynamic, dynamic>.from(raw)
        ..remove('localAudioPath')
        ..remove('localArtworkPath'));

  void seek(double value) {
    _progress = value.clamp(0.0, 1.0).toDouble();
    if (_hasAudioSource) {
      final duration = _audioPlayer.duration ?? currentPlaybackDuration;
      final target = Duration(
        milliseconds: (duration.inMilliseconds * _progress).round(),
      );
      _audioPlayer.seek(target);
    }
    notifyListeners();
  }

  void next() {
    final track = _currentTrack;
    if (track.deezerId != null) {
      unawaited(FlowLyApiService.instance.recordEvent(
        deezerId: track.deezerId!,
        eventType: 'skip',
        playedMs: position.inMilliseconds,
        durationMs: track.duration.inMilliseconds,
      ));
    }
    unawaited(_playNextFromQueue());
  }

  /// With [restart], a press well into a song starts it over first.
  void previous({bool restart = true}) {
    final track = _currentTrack;
    final currentPosition = position;
    final playbackLength = currentPlaybackDuration;

    // For normal-length tracks, the first press restarts the song. A second
    // press at the beginning moves to the previous queue item.
    if (restart &&
        playbackLength > const Duration(seconds: 20) &&
        currentPosition > const Duration(seconds: 3)) {
      unawaited(_audioPlayer.seek(Duration.zero));
      _progress = 0;
      notifyListeners();
      return;
    }

    if (track.deezerId != null) {
      unawaited(FlowLyApiService.instance.recordEvent(
        deezerId: track.deezerId!,
        eventType: 'skip',
        playedMs: currentPosition.inMilliseconds,
        durationMs: track.duration.inMilliseconds,
      ));
    }
    // History is kept separately. The upcoming queue stays in place behind the
    // previous track, so Next returns to where the listener was.
    if (_previousTracks.isEmpty) return;
    final previousTrack = _previousTracks.removeLast();
    if (_cycleStart > _previousTracks.length) {
      _cycleStart = _previousTracks.length;
    }
    _playQueue = [
      previousTrack,
      ..._playQueue.where((item) => !_sameTrack(item, previousTrack)),
    ];
    unawaited(_playTrack(
      previousTrack,
      preserveQueue: true,
      recordHistory: false,
    ));
  }

  @override
  void dispose() {
    _audioRequest++;
    _audioPlayer.dispose();
    searchHistoryRevision.dispose();
    super.dispose();
  }
}
