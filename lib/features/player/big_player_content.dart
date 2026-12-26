import '../../core/data/metadata/ai_labels.dart';
import '../../core/ui/download_ring.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/data/api/flowly_api_service.dart';
import '../../core/data/metadata/track_metadata.dart';
import '../../core/ui/flowly_sheet.dart';
import 'artist_tap.dart';
import 'sleep_timer_sheet.dart';
import 'player_controller.dart';
import 'vertical_track_label.dart';

class Track {
  const Track(
    this.title,
    this.artist, {
    required this.id,
    required this.playerTrack,
  });

  final String id;
  final String title;
  final String artist;
  final PlayerTrack playerTrack;
}

enum DlState { idle, busy, done, deleting }

/// Старый макет большого плеера с отдельными, независимыми анимациями лайка
/// и скачивания/удаления. Воспроизведение остаётся демо-режимом без аудиодвижка.
class BigPlayerContent extends StatefulWidget {
  const BigPlayerContent({
    super.key,
    required this.player,
    required this.active,
    required this.onOpenLyrics,
    required this.onOpenArtist,
  });

  final PlayerController player;
  final bool active;
  final VoidCallback onOpenLyrics;
  final ValueChanged<ArtistCredit> onOpenArtist;

  @override
  State<BigPlayerContent> createState() => _BigPlayerContentState();
}

class _BigPlayerContentState extends State<BigPlayerContent>
    with TickerProviderStateMixin {
  static const _downloadDuration = Duration(milliseconds: 1300);

  late final Ticker _ticker;
  Duration? _lastElapsed;
  double _t = 0;
  double _shown = 0;
  final ValueNotifier<double> _shownPosition = ValueNotifier<double>(0);

  late final AnimationController _pop;
  late final Animation<double> _popAnim;
  late final AnimationController _ring;
  late final AnimationController _arrowController;
  late final AnimationController _doneController;
  late final AnimationController _del;

  late Track _track;
  final Map<String, bool> _likes = <String, bool>{};
  final Set<String> _downloaded = <String>{};
  final Set<String> _busy = <String>{};
  final Map<String, DateTime> _busyStartedAt = <String, DateTime>{};
  DlState _dl = DlState.idle;
  bool _reduceMotion = false;

  PlayerController get _player => widget.player;
  Widget _artistLine(BuildContext context) {
    const style = TextStyle(
      color: Colors.white70,
      fontSize: 16,
      fontWeight: FontWeight.w400,
    );
    final metadata = TrackMetadataService.instance;
    final track = _track.playerTrack;
    final text = metadata.artistLine(track);
    return GestureDetector(
      key: const ValueKey('big-player-artist'),
      behavior: HitTestBehavior.opaque,
      onTapUp: (details) {
        final credits = metadata.creditsFor(track);
        final index = artistIndexAt(
          names: [for (final credit in credits) credit.name],
          dx: details.localPosition.dx,
          style: DefaultTextStyle.of(context).style.merge(style),
          textScaler: MediaQuery.textScalerOf(context),
        );
        widget.onOpenArtist(credits[index]);
      },
      child: VerticalTrackLabel(
        text: text,
        trackKey: _track.id,
        height: 24,
        duration: _reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 210),
        style: style,
      ),
    );
  }

  double get _durationSeconds =>
      math.max(1.0, _player.currentPlaybackDuration.inMilliseconds / 1000.0);

  Track _trackFor(PlayerTrack source) => Track(
        source.title,
        source.artist,
        id: source.deezerId?.toString() ?? '${source.title}|${source.artist}',
        playerTrack: source,
      );

  @override
  void initState() {
    super.initState();
    _track = _trackFor(_player.currentTrack);
    _t = _player.progress * _durationSeconds;
    _shown = _t;
    _shownPosition.value = _shown;

    _pop = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 380),
    );
    _popAnim = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween(begin: 1.0, end: 1.3)
            .chain(CurveTween(curve: const Cubic(.3, 1.6, .5, 1))),
        weight: 45,
      ),
      TweenSequenceItem(
        tween: Tween(begin: 1.3, end: 1.0)
            .chain(CurveTween(curve: Curves.easeOut)),
        weight: 55,
      ),
    ]).animate(_pop);

    _ring = AnimationController(vsync: this, duration: _downloadDuration);
    _arrowController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
    );
    _doneController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
    );
    _del = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1250),
    );

    _player.addListener(_handlePlayerChanged);
    _player.setExternalPlaybackClock(widget.active);
    _downloaded.addAll(_player.savedTracks.map(
      (item) => item.deezerId?.toString() ?? '${item.title}|${item.artist}',
    ));
    for (final item in _player
            .playlistById(PlayerController.favoritesPlaylistId)
            ?.tracks ??
        const <PlayerTrack>[]) {
      _likes[item.deezerId?.toString() ?? '${item.title}|${item.artist}'] = true;
    }

    _ticker = createTicker(_onTick);
    if (widget.active) _ticker.start();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _refreshDownload(animate: false);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.disableAnimationsOf(context);
    if (reduce == _reduceMotion) return;
    _reduceMotion = reduce;
    final short = reduce ? Duration.zero : const Duration(milliseconds: 200);
    _pop.duration =
        reduce ? Duration.zero : const Duration(milliseconds: 380);
    _ring.duration = reduce ? Duration.zero : _downloadDuration;
    _arrowController.duration = short;
    _doneController.duration = short;
    _del.duration =
        reduce ? Duration.zero : const Duration(milliseconds: 1250);
  }

  @override
  void didUpdateWidget(covariant BigPlayerContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active == widget.active) return;
    _lastElapsed = null;
    if (widget.active) {
      // Re-sync to the internal playback clock after the mini-player was active.
      _t = (_player.progress * _durationSeconds)
          .clamp(0.0, _durationSeconds).toDouble();
      _shown = _t;
      _shownPosition.value = _shown;
      _player.setExternalPlaybackClock(true);
      _ticker.start();
    } else {
      _ticker.stop();
      _player.setExternalPlaybackClock(false);
    }
  }

  void _onTick(Duration elapsed) {
    final previous = _lastElapsed;
    _lastElapsed = elapsed;
    if (previous == null) return;
    final dt = (elapsed - previous).inMicroseconds / 1000000.0;
    if (dt <= 0) return;

    _t = (_player.progress * _durationSeconds)
        .clamp(0.0, _durationSeconds).toDouble();
    _shown += (_t - _shown) * math.min(1.0, dt * 12.0).toDouble();
    _shownPosition.value = _shown.clamp(0.0, _durationSeconds).toDouble();
  }

  void _handlePlayerChanged() {
    final next = _trackFor(_player.currentTrack);
    if (next.id != _track.id) {
      // Если во время анимации удаления переключили песню, отменяем только её.
      if (_dl == DlState.deleting) {
        _del.stop();
        _del.value = 0;
      }
      _track = next;
      _t = (_player.progress * _durationSeconds)
          .clamp(0.0, _durationSeconds).toDouble();
      _shown = _t;
      _shownPosition.value = _shown;
      _refreshLike();
      _refreshDownload();
      if (mounted) setState(() {});
      return;
    }

    final favorite = _isFavorite(_track);
    if (_likes[_track.id] != favorite && mounted) {
      setState(() => _likes[_track.id] = favorite);
    }
    if (_syncDownloadsFromLibrary()) _refreshDownload();
  }

  bool _isFavorite(Track track) =>
      _player.isTrackFavorite(track.playerTrack);

  void _refreshLike() {
    final liked = _isFavorite(_track);
    if (_likes[_track.id] == liked || !mounted) return;
    setState(() => _likes[_track.id] = liked);
  }

  void _onLikeTap() {
    final liked = !(_likes[_track.id] ?? _isFavorite(_track));
    setState(() => _likes[_track.id] = liked);
    _pop.forward(from: 0);
    if (liked) {
      unawaited(_player.addTrackToPlaylist(
        PlayerController.favoritesPlaylistId,
        _track.playerTrack,
      ));
    } else {
      unawaited(_player.removeTrackFromPlaylist(
        PlayerController.favoritesPlaylistId,
        _track.playerTrack,
      ));
    }
  }

  bool _syncDownloadsFromLibrary() {
    final fromLibrary = _player.savedTracks
        .map((item) => item.deezerId?.toString() ?? '${item.title}|${item.artist}')
        .toSet();
    final before = Set<String>.from(_downloaded);
    _downloaded.addAll(fromLibrary);
    _downloaded.removeWhere(
      (key) => !fromLibrary.contains(key) && !_busy.contains(key),
    );
    return before.length != _downloaded.length ||
        !before.containsAll(_downloaded);
  }

  void _refreshDownload({bool animate = true}) {
    if (!mounted) return;
    final key = _track.id;
    final nextState = _downloaded.contains(key)
        ? DlState.done
        : _busy.contains(key)
            ? DlState.busy
            : DlState.idle;

    if (_dl == DlState.deleting && nextState != DlState.deleting) {
      _del.stop();
      _del.value = 0;
    }
    if (_dl != nextState) setState(() => _dl = nextState);

    switch (nextState) {
      case DlState.idle:
        _ring.stop();
        _ring.value = 0;
        if (animate) {
          _arrowController.reverse();
          _doneController.reverse();
        } else {
          _arrowController.value = 0;
          _doneController.value = 0;
        }
        break;
      case DlState.busy:
        _doneController.value = 0;
        if (animate) {
          _arrowController.forward();
        } else {
          _arrowController.value = 1;
        }
        final started = _busyStartedAt[key];
        final elapsed =
            started == null ? 0 : DateTime.now().difference(started).inMilliseconds;
        final progress = (elapsed / _downloadDuration.inMilliseconds)
            .clamp(0.0, 1.0).toDouble();
        _ring.stop();
        _ring.value = progress;
        if (progress < 1) {
          _ring.animateTo(
            1,
            duration: Duration(
              milliseconds: math.max(
                0,
                _downloadDuration.inMilliseconds - elapsed,
              ).toInt(),
            ),
            curve: Curves.linear,
          );
        }
        break;
      case DlState.done:
        _ring.stop();
        _ring.value = 1;
        if (animate) {
          _arrowController.forward();
          _doneController.forward();
        } else {
          _arrowController.value = 1;
          _doneController.value = 1;
        }
        break;
      case DlState.deleting:
        break;
    }
  }

  void _startDownload() {
    final key = _track.id;
    if (_busy.contains(key)) return;
    final target = _track;
    _busy.add(key);
    _busyStartedAt[key] = DateTime.now();
    setState(() => _dl = DlState.busy);
    _arrowController.forward();
    _doneController.reverse();
    _ring.repeat();
    unawaited(() async {
      try {
        await _player.downloadTrack(target.playerTrack);
        _busy.remove(key);
        _busyStartedAt.remove(key);
        _downloaded.add(key);
        if (!mounted || _track.id != key) return;
        setState(() => _dl = DlState.done);
        _ring.stop();
        _ring.value = 1;
        _arrowController.forward();
        _doneController.forward();
      } catch (error) {
        final wasActive = _busy.remove(key);
        _busyStartedAt.remove(key);
        _ring.stop();
        _ring.value = 0;
        if (!mounted || !wasActive) return;
        if (_track.id == key) setState(() => _dl = DlState.idle);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Не удалось скачать трек. Проверь подключение и повтори попытку.')),
        );
        _arrowController.reverse();
        _doneController.reverse();
      }
    }());
  }

  void _cancelDownload() {
    final key = _track.id;
    _busy.remove(key);
    unawaited(_player.cancelDownload(_track.playerTrack));
    _busyStartedAt.remove(key);
    _ring.stop();
    _ring.value = 0;
    setState(() => _dl = DlState.idle);
    _arrowController.reverse();
    _doneController.reverse();
  }

  Future<void> _onDownloadTap() async {
    switch (_dl) {
      case DlState.idle:
        _startDownload();
        break;
      case DlState.busy:
        _cancelDownload();
        break;
      case DlState.done:
        final target = _track;
        final ok = await showDeleteDialog(
          context,
          target.playerTrack,
          disableAnimations: _reduceMotion,
        );
        if (ok != true || !mounted) return;
        _downloaded.remove(target.id);
        await _player.removeDownload(target.playerTrack);
        if (!mounted) return;
        if (_track.id == target.id) {
          setState(() => _dl = DlState.deleting);
          try {
            await _del.forward(from: 0).orCancel;
          } on TickerCanceled {
            return;
          }
          if (mounted && _dl == DlState.deleting) {
            setState(() => _dl = DlState.idle);
            _arrowController.reverse();
            _doneController.reverse();
            _ring.value = 0;
          }
        } else {
          _refreshDownload();
        }
        break;
      case DlState.deleting:
        break;
    }
  }

  Future<void> _shareCurrentTrack() async {
    await SharePlus.instance.share(
      ShareParams(
        title: 'FlowLy',
        text: '${_track.title} — ${_track.artist}\nСлушаю в FlowLy',
      ),
    );
  }

  Future<void> _reportCurrentTrackAsAi() async {
    final deezerId = _track.playerTrack.deezerId;
    if (deezerId == null) return;
    final confirmed = await showFlowLySheet<bool>(
      context,
      (sheetContext) => FlowLySheet(
        title: 'Пожаловаться на ИИ-трек',
        subtitle:
            'Отправить команде FlowLy жалобу на возможную ИИ-генерацию этого трека?',
        actionLabel: 'Отправить',
        onAction: () => Navigator.pop(sheetContext, true),
        children: const [],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await FlowLyApiService.instance.reportAiTrack(deezerId);
      await AiLabels.instance.markReported(deezerId);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Жалоба отправлена')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Не удалось отправить жалобу')),
        );
      }
    }
  }

  void _seek(double value) {
    _t = (value * _durationSeconds).clamp(0.0, _durationSeconds).toDouble();
    _shown = _t;
    _shownPosition.value = _shown;
    _player.seek(value.clamp(0.0, 1.0).toDouble());
  }

  static String _formatSeconds(double value) {
    final total = value.floor().clamp(0, 24 * 60 * 60);
    return '${total ~/ 60}:${(total % 60).toString().padLeft(2, '0')}';
  }

  @override
  void dispose() {
    _player.removeListener(_handlePlayerChanged);
    _player.setExternalPlaybackClock(false);
    _ticker.dispose();
    _busy.clear();
    _shownPosition.dispose();
    _pop.dispose();
    _ring.dispose();
    _arrowController.dispose();
    _doneController.dispose();
    _del.dispose();
    super.dispose();
  }

  Future<void> _showQueue() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF202020),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) => AnimatedBuilder(
        animation: _player,
        builder: (context, _) {
          final tracks = _player.queue;
          final currentIndex = _player.currentQueueIndex;
          final visibleTracks =
              tracks.isEmpty ? <PlayerTrack>[_player.currentTrack] : tracks;
          return SafeArea(
            child: SizedBox(
              height: MediaQuery.sizeOf(sheetContext).height * .72,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      margin: const EdgeInsets.only(top: 12, bottom: 18),
                      decoration: BoxDecoration(
                        color: Colors.white30,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Очередь воспроизведения',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 19,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Text(
                          '${visibleTracks.length} треков',
                          style: const TextStyle(color: Colors.white54, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: ReorderableListView.builder(
                      buildDefaultDragHandles: false,
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                      itemCount: visibleTracks.length,
                      onReorder: _player.moveInQueue,
                      itemBuilder: (context, index) {
                        final track = visibleTracks[index];
                        final isCurrent = index == currentIndex ||
                            (currentIndex < 0 && index == 0);
                        // Only what is still to play can be moved or removed.
                        final canEdit = !isCurrent && index > currentIndex;
                        final key = ValueKey(
                          'queue:${track.deezerId ?? track.videoId}:'
                          '${track.title}:${track.artist}',
                        );
                        final row = ListTile(
                          contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                          leading: ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: SizedBox(
                              width: 46,
                              height: 46,
                              child: track.imageUrl != null && track.imageUrl!.isNotEmpty
                                  ? Image.network(
                                      track.imageUrl!,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, __, ___) => ColoredBox(
                                        color: track.color,
                                        child: const Icon(Icons.music_note_rounded,
                                            color: Colors.white70),
                                      ),
                                    )
                                  : ColoredBox(
                                      color: track.color,
                                      child: const Icon(Icons.music_note_rounded,
                                          color: Colors.white70),
                                    ),
                            ),
                          ),
                          title: Text(
                            track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w500,
                            ),
                          ),
                          subtitle: Text(
                            isCurrent ? 'Сейчас играет · ${track.artist}' : track.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: isCurrent ? Colors.white70 : Colors.white54,
                              fontSize: 12,
                            ),
                          ),
                          trailing: isCurrent
                              ? _NowPlayingBars(isPlaying: _player.isPlaying)
                              : Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      _formatSeconds(track.playbackDuration.inSeconds.toDouble()),
                                      style: const TextStyle(color: Colors.white38, fontSize: 11),
                                    ),
                                    if (canEdit)
                                      ReorderableDragStartListener(
                                        index: index,
                                        child: const SizedBox(
                                          width: 40,
                                          height: 44,
                                          child: Icon(
                                            Icons.drag_handle_rounded,
                                            color: Colors.white54,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                          onTap: isCurrent
                              ? () => Navigator.of(sheetContext).pop()
                              : () {
                                  Navigator.of(sheetContext).pop();
                                  unawaited(_player.playQueuedTrack(track));
                                },
                        );
                        if (!canEdit) return KeyedSubtree(key: key, child: row);
                        return Dismissible(
                          key: key,
                          direction: DismissDirection.endToStart,
                          background: Container(
                            alignment: Alignment.centerRight,
                            padding: const EdgeInsets.only(right: 22),
                            color: Colors.red.withValues(alpha: .18),
                            child: const Icon(
                              Icons.delete_outline_rounded,
                              color: Colors.redAccent,
                            ),
                          ),
                          onDismissed: (_) => _player.removeFromQueue(track),
                          child: row,
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ink = scheme.onSurface;
    final duration = _durationSeconds;
    final metadataWidth = (MediaQuery.sizeOf(context).width - 40 - 52)
        .clamp(100.0, 10000.0);
    final titlePainter = TextPainter(
      text: TextSpan(
        text: _track.title,
        style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
      ),
      textDirection: Directionality.of(context),
      maxLines: 2,
    )..layout(maxWidth: metadataWidth);
    final titleLineCount = titlePainter.computeLineMetrics().length.clamp(1, 2);
    final titleHeight = titleLineCount == 1 ? 30.0 : 58.0;

    return SingleChildScrollView(
      physics: const ClampingScrollPhysics(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      height: 88,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          VerticalTrackLabel(
                            text: _track.title,
                            trackKey: _track.id,
                            height: titleHeight,
                            duration: _reduceMotion
                                ? Duration.zero
                                : const Duration(milliseconds: 230),
                            maxLines: 2,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 24,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          ListenableBuilder(
                            listenable: TrackMetadataService.instance,
                            builder: (context, _) => _artistLine(context),
                          ),
                          if (_player.playbackError != null)
                            Expanded(
                              child: Align(
                                alignment: Alignment.bottomLeft,
                                child: Text(
                                  _player.playbackError!,
                                  style: const TextStyle(
                                    color: Colors.white54,
                                    fontSize: 11,
                                  ),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                          else
                            const Spacer(),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 44,
                height: 44,
                child: Center(
                  child: IconButton(
                    tooltip: 'Пожаловаться',
                    padding: EdgeInsets.zero,
                    iconSize: 22,
                    icon: const Icon(Icons.report_outlined, color: Colors.white70),
                    onPressed: () => unawaited(_reportCurrentTrackAsAi()),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              _LikeAction(
                liked: _likes[_track.id] ?? _isFavorite(_track),
                pop: _popAnim,
                duration: _reduceMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 200),
                ink: ink,
                onTap: _onLikeTap,
              ),
            ],
          ),
          const SizedBox(height: 28),
          ValueListenableBuilder<double>(
            valueListenable: _shownPosition,
            builder: (context, seconds, _) => Column(
              children: [
                Material(
                  color: Colors.transparent,
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      activeTrackColor: Colors.white,
                      inactiveTrackColor: Colors.white24,
                      thumbColor: Colors.white,
                      overlayColor: Colors.transparent,
                      trackHeight: 4,
                    ),
                    child: Slider(
                      value: (seconds / duration).clamp(0.0, 1.0).toDouble(),
                      onChanged: _seek,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        _formatSeconds(seconds),
                        style: const TextStyle(
                          color: Colors.white60,
                          fontSize: 12,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                      Text(
                        _formatSeconds(duration),
                        style: const TextStyle(
                          color: Colors.white60,
                          fontSize: 12,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 28),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _RoundAction(
                icon: Icons.share_rounded,
                label: 'Поделиться треком',
                onTap: () => unawaited(_shareCurrentTrack()),
              ),
              _RoundAction(
                icon: Icons.skip_previous_rounded,
                label: 'Предыдущий трек',
                onTap: _player.previous,
              ),
              Semantics(
                button: true,
                label: _player.isPlaying ? 'Пауза' : 'Играть',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _player.togglePlay,
                  child: Container(
                    width: 68,
                    height: 68,
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      _player.isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      color: Colors.black,
                      size: 42,
                    ),
                  ),
                ),
              ),
              _RoundAction(
                icon: Icons.skip_next_rounded,
                label: 'Следующий трек',
                onTap: _player.next,
              ),
              _DownloadAction(
                state: _dl,
                revision: _player.downloadRevision,
                progress: () =>
                    _player.downloadProgressOf(_track.playerTrack) ?? 0,
                ink: ink,
                ring: _ring,
                arrowController: _arrowController,
                doneController: _doneController,
                deleting: _del,
                reduceMotion: _reduceMotion,
                onTap: _dl == DlState.deleting
                    ? null
                    : () => unawaited(_onDownloadTap()),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                tooltip: 'Перемешать',
                onPressed: _player.toggleShuffle,
                color: _player.isShuffled ? Colors.white : Colors.white60,
                icon: const Icon(Icons.shuffle_rounded),
              ),
              IconButton(
                tooltip: switch (_player.repeatMode) {
                  PlaybackRepeatMode.off => 'Повтор выключен',
                  PlaybackRepeatMode.one => 'Повтор трека',
                  PlaybackRepeatMode.all => 'Повтор очереди',
                },
                onPressed: _player.cycleRepeatMode,
                color: _player.repeatMode == PlaybackRepeatMode.off ? Colors.white60 : Colors.white,
                icon: Icon(
                  _player.repeatMode == PlaybackRepeatMode.one
                      ? Icons.repeat_one_rounded
                      : Icons.repeat_rounded,
                ),
              ),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onOpenLyrics,
                child: const _LyricsLetterButton(),
              ),
              IconButton(
                tooltip: 'Таймер сна',
                onPressed: () => unawaited(showSleepTimerSheet(context)),
                color: _player.hasSleepTimer ? Colors.white : Colors.white60,
                icon: const Icon(Icons.bedtime_outlined),
              ),
              IconButton(
                tooltip: 'Очередь',
                onPressed: () => unawaited(_showQueue()),
                color: Colors.white,
                icon: const Icon(Icons.queue_music_rounded),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RoundAction extends StatelessWidget {
  const _RoundAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Center(
              child: Icon(icon, color: Colors.white, size: 26),
            ),
          ),
        ),
      );
}

class _LikeAction extends StatelessWidget {
  const _LikeAction({
    required this.liked,
    required this.pop,
    required this.duration,
    required this.ink,
    required this.onTap,
  });

  final bool liked;
  final Animation<double> pop;
  final Duration duration;
  final Color ink;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        toggled: liked,
        label: liked ? 'Убрать из избранного' : 'Добавить в избранное',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Center(
              child: AnimatedBuilder(
                animation: pop,
                builder: (context, child) => Transform.scale(
                  scale: pop.value,
                  child: child,
                ),
                child: AnimatedSwitcher(
                  duration: duration,
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: ScaleTransition(scale: animation, child: child),
                  ),
                  child: Icon(
                    liked ? Icons.favorite : Icons.favorite_border,
                    key: ValueKey<bool>(liked),
                    color: liked ? const Color(0xFFE0313F) : ink,
                    size: 24,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}

class _DownloadAction extends StatelessWidget {
  const _DownloadAction({
    required this.state,
    required this.revision,
    required this.progress,
    required this.ink,
    required this.ring,
    required this.arrowController,
    required this.doneController,
    required this.deleting,
    required this.reduceMotion,
    required this.onTap,
  });

  final DlState state;
  final ValueListenable<int> revision;
  final double Function() progress;
  final Color ink;
  final AnimationController ring;
  final AnimationController arrowController;
  final AnimationController doneController;
  final AnimationController deleting;
  final bool reduceMotion;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: state == DlState.deleting
            ? 'Удаление загрузки'
            : state == DlState.done
                ? 'Удалить из загрузок'
                : state == DlState.busy
                    ? 'Отменить загрузку'
                    : 'Скачать трек',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Center(
              child: state == DlState.busy
                  ? ValueListenableBuilder<int>(
                      valueListenable: revision,
                      builder: (context, _, __) =>
                          DownloadRing(progress: progress(), color: ink),
                    )
                  : AnimatedBuilder(
                animation: Listenable.merge([
                  ring,
                  arrowController,
                  doneController,
                  deleting,
                ]),
                builder: (context, _) => AnimatedScale(
                  scale: 1,
                  duration: reduceMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 150),
                  child: CustomPaint(
                    size: const Size(24, 24),
                    painter: DownloadPainter(
                      state: state,
                      ink: ink,
                      ring: ring.value,
                      arrowScale: 1 - .45 * arrowController.value,
                      arrowAlpha: 1 - doneController.value,
                      checkAlpha: doneController.value,
                      del: deleting.value,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}

class DownloadPainter extends CustomPainter {
  const DownloadPainter({
    required this.state,
    required this.ink,
    required this.ring,
    required this.arrowScale,
    required this.arrowAlpha,
    required this.checkAlpha,
    required this.del,
  });

  final DlState state;
  final Color ink;
  final double ring;
  final double arrowScale;
  final double arrowAlpha;
  final double checkAlpha;
  final double del;

  Paint _stroke([double alpha = 1]) => Paint()
    ..color = ink.withValues(alpha: alpha.clamp(0.0, 1.0).toDouble())
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.8
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..isAntiAlias = true;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width == 0 || size.height == 0) return;
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);

    if (state == DlState.deleting) {
      _paintDeleting(canvas);
      canvas.restore();
      return;
    }
    if (state == DlState.busy || state == DlState.done) {
      canvas.drawArc(
        Rect.fromCircle(center: const Offset(12, 12), radius: 9),
        -math.pi / 2,
        2 * math.pi * ring.clamp(0.0, 1.0).toDouble(),
        false,
        _stroke(),
      );
    }
    if (arrowAlpha > 0) {
      canvas.save();
      canvas.translate(12, 12);
      canvas.scale(arrowScale);
      canvas.translate(-12, -12);
      final paint = _stroke(arrowAlpha);
      final path = Path()
        ..moveTo(12, 4)
        ..lineTo(12, 15)
        ..moveTo(7.5, 10.5)
        ..lineTo(12, 15)
        ..lineTo(16.5, 10.5);
      canvas.drawPath(path, paint);
      if (state == DlState.idle || state == DlState.busy) {
        canvas.drawLine(const Offset(5, 20), const Offset(19, 20), paint);
      }
      canvas.restore();
    }
    if (checkAlpha > 0) {
      final check = Path()
        ..moveTo(7.5, 12.5)
        ..lineTo(10.5, 15.5)
        ..lineTo(16.5, 9);
      canvas.drawPath(check, _stroke(checkAlpha));
    }
    canvas.restore();
  }

  void _paintDeleting(Canvas canvas) {
    final ms = del.clamp(0.0, 1.0).toDouble() * 1250;
    final u = del.clamp(0.0, 1.0).toDouble();
    final q = ((ms - 1000) / 250).clamp(0.0, 1.0).toDouble();

    canvas.save();
    canvas.translate(12, 20.5);
    canvas.scale(1 - .4 * q);
    canvas.translate(-12, -20.5);
    canvas.saveLayer(
      const Rect.fromLTWH(0, 0, 24, 24),
      Paint()..color = ink.withValues(alpha: 1 - q),
    );

    final circle = RRect.fromRectAndRadius(
      const Rect.fromLTWH(3, 3, 18, 18),
      const Radius.circular(9),
    );
    final bin = RRect.fromRectAndRadius(
      const Rect.fromLTWH(6.5, 9, 11, 11.5),
      const Radius.circular(2.4),
    );
    final morph = Curves.easeInOutCubic.transform(
      (ms / 420).clamp(0.0, 1.0).toDouble(),
    );
    canvas.drawRRect(RRect.lerp(circle, bin, morph)!, _stroke());

    final lidAlpha = _keys(u, const [(0, 0), (.22, 0), (.34, 1), (1, 1)]);
    final dy = _keys(u, const [(0, -5), (.22, -5), (.34, 0), (1, 0)]);
    final angle = _keys(
      u,
      const [(0, 0), (.34, 0), (.46, 26), (.62, 26), (.74, 0), (1, 0)],
    );
    final lid = Path()
      ..moveTo(4.5, 6.5)
      ..lineTo(19.5, 6.5)
      ..moveTo(9.5, 6.5)
      ..lineTo(9.5, 5)
      ..cubicTo(9.5, 4.3, 10, 3.8, 10.7, 3.8)
      ..lineTo(13.3, 3.8)
      ..cubicTo(14, 3.8, 14.5, 4.3, 14.5, 5)
      ..lineTo(14.5, 6.5);
    canvas.save();
    canvas.translate(0, dy);
    canvas.translate(19.5, 6.5);
    canvas.rotate(angle * math.pi / 180);
    canvas.translate(-19.5, -6.5);
    canvas.drawPath(lid, _stroke(lidAlpha));
    canvas.restore();

    final interiorAlpha =
        _keys(u, const [(0, 0), (.28, 0), (.40, 1), (.84, 1), (1, 1)]);
    final interior = _stroke(interiorAlpha);
    canvas.drawLine(const Offset(10.2, 12.2), const Offset(10.2, 17.5), interior);
    canvas.drawLine(const Offset(13.8, 12.2), const Offset(13.8, 17.5), interior);

    final ck = Curves.easeIn.transform(
      ((ms - 300) / 500).clamp(0.0, 1.0).toDouble(),
    );
    canvas.save();
    canvas.translate(12, 12.25 + 6 * ck);
    canvas.scale(1 - .65 * ck);
    canvas.translate(-12, -12.25);
    final check = Path()
      ..moveTo(7.5, 12.5)
      ..lineTo(10.5, 15.5)
      ..lineTo(16.5, 9);
    canvas.drawPath(check, _stroke(1 - ck));
    canvas.restore();

    canvas.restore();
    canvas.restore();
  }

  static double _keys(double u, List<(double, double)> k) {
    if (u <= k.first.$1) return k.first.$2;
    for (var i = 1; i < k.length; i++) {
      if (u <= k[i].$1) {
        final a = k[i - 1];
        final b = k[i];
        return a.$2 + (b.$2 - a.$2) * ((u - a.$1) / (b.$1 - a.$1));
      }
    }
    return k.last.$2;
  }

  @override
  bool shouldRepaint(covariant DownloadPainter oldDelegate) =>
      oldDelegate.state != state ||
      oldDelegate.ink != ink ||
      oldDelegate.ring != ring ||
      oldDelegate.arrowScale != arrowScale ||
      oldDelegate.arrowAlpha != arrowAlpha ||
      oldDelegate.checkAlpha != checkAlpha ||
      oldDelegate.del != del;
}

Future<bool?> showDeleteDialog(
  BuildContext context,
  PlayerTrack track, {
  required bool disableAnimations,
}) {
  return showGeneralDialog<bool>(
    context: context,
    useRootNavigator: true,
    barrierDismissible: true,
    barrierLabel: 'Закрыть',
    barrierColor: Colors.black.withValues(alpha: .5),
    transitionDuration: disableAnimations
        ? Duration.zero
        : const Duration(milliseconds: 240),
    pageBuilder: (ctx, _, __) => _DeleteDialog(track: track),
    transitionBuilder: (ctx, animation, _, child) {
      if (disableAnimations) return child;
      final curve = CurvedAnimation(
        parent: animation,
        curve: const Cubic(.3, 1.3, .5, 1),
        reverseCurve: Curves.easeIn,
      );
      return FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, .05),
            end: Offset.zero,
          ).animate(curve),
          child: ScaleTransition(
            scale: Tween<double>(begin: .92, end: 1).animate(curve),
            child: child,
          ),
        ),
      );
    },
  );
}

class _DeleteDialog extends StatelessWidget {
  const _DeleteDialog({required this.track});
  final PlayerTrack track;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ink = scheme.onSurface;
    final body =
        'Трек «${track.title}» от автора ${track.artist} будет удалён из загрузок.';
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: Semantics(
          scopesRoute: true,
          namesRoute: true,
          label: 'Удалить трек? $body',
          child: Material(
            color: scheme.surface,
            borderRadius: BorderRadius.circular(22),
            elevation: 16,
            shadowColor: Colors.black.withValues(alpha: .24),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(22),
              side: BorderSide(color: ink.withValues(alpha: .1)),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Удалить трек?',
                    style: TextStyle(
                      color: ink,
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    body,
                    style: TextStyle(
                      color: scheme.onSurfaceVariant,
                      fontSize: 15,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 46,
                          child: TextButton(
                            autofocus: true,
                            onPressed: () => Navigator.of(context).pop(false),
                            style: TextButton.styleFrom(
                              backgroundColor: ink.withValues(alpha: .1),
                              foregroundColor: ink,
                              shape: const StadiumBorder(),
                              overlayColor: Colors.transparent,
                            ),
                            child: const Text('Нет'),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: SizedBox(
                          height: 46,
                          child: TextButton(
                            onPressed: () => Navigator.of(context).pop(true),
                            style: TextButton.styleFrom(
                              backgroundColor: const Color(0xFFE0313F),
                              foregroundColor: Colors.white,
                              shape: const StadiumBorder(),
                              overlayColor: Colors.transparent,
                            ),
                            child: const Text('Да'),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LyricsLetterButton extends StatelessWidget {
  const _LyricsLetterButton();

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Текст песни',
        child: Container(
          width: 34,
          height: 34,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: const Color(0xFF24262B),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colors.white12),
          ),
          child: const Text(
            'Т',
            style: TextStyle(
              color: Colors.white,
              fontSize: 20,
              fontWeight: FontWeight.w900,
              height: 1,
              letterSpacing: -1.2,
            ),
          ),
        ),
      );
}


/// Three moving level bars used only for the active queue row.
class _NowPlayingBars extends StatefulWidget {
  const _NowPlayingBars({required this.isPlaying});

  final bool isPlaying;

  @override
  State<_NowPlayingBars> createState() => _NowPlayingBarsState();
}

class _NowPlayingBarsState extends State<_NowPlayingBars>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animation;
  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    _animation = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 860),
    );
    if (widget.isPlaying) _animation.repeat();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant _NowPlayingBars oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isPlaying != widget.isPlaying) _syncAnimation();
  }

  void _syncAnimation() {
    if (widget.isPlaying && !_reduceMotion) {
      if (!_animation.isAnimating) _animation.repeat();
    } else {
      _animation.stop();
      _animation.value = .25;
    }
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      key: const ValueKey('queue_now_playing_bars'),
      width: 22,
      height: 24,
      child: AnimatedBuilder(
        animation: _animation,
        builder: (context, _) {
          final phase = _animation.value * math.pi * 2;
          const pausedHeights = <double>[8, 16, 11];
          return Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: List<Widget>.generate(3, (index) {
              final height = widget.isPlaying && !_reduceMotion
                  ? 5 + (math.sin(phase + index * 2.05) + 1) * 6.5
                  : pausedHeights[index];
              return Container(
                width: 3.5,
                height: height,
                margin: const EdgeInsets.symmetric(horizontal: 1.15),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(3),
                ),
              );
            }),
          );
        },
      ),
    );
  }

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }
}
