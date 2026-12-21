import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../core/data/lyrics/lrclib_service.dart';
import 'animated_music_player.dart' show AlbumCover;
import 'player_controller.dart';

class LyricsImmersiveLayer extends StatefulWidget {
  const LyricsImmersiveLayer({
    super.key,
    required this.player,
    required this.progress,
    required this.onClose,
  });

  final PlayerController player;
  final double progress;
  final VoidCallback onClose;

  @override
  State<LyricsImmersiveLayer> createState() => _LyricsImmersiveLayerState();
}

class _LyricsImmersiveLayerState extends State<LyricsImmersiveLayer>
    with TickerProviderStateMixin {
  static const double _lineExtent = 112;
  static const Duration _lyricsLeadIn = Duration(milliseconds: 150);
  static const int _fallbackSweepMaxMs = 7000;

  late final Ticker _positionTicker;
  final ScrollController _scroll = ScrollController();
  final ValueNotifier<int> _activeLine = ValueNotifier<int>(-1);
  final ValueNotifier<Duration> _playbackPosition =
      ValueNotifier<Duration>(Duration.zero);
  TrackLyrics? _lyrics;
  bool _loading = true;
  String? _loadedTrackId;
  int _request = 0;
  int _lastScrolledLine = -1;

  String _trackId(PlayerTrack track) =>
      track.deezerId?.toString() ?? '${track.title}|${track.artist}';

  @override
  void initState() {
    super.initState();
    _positionTicker = createTicker((_) {
      // Sample the audio clock every frame so the LRC shader does not inherit
      // the coarse 200 ms cadence of positionStream notifications.
      final position = widget.player.position;
      if (_playbackPosition.value != position) {
        _playbackPosition.value = position;
      }
      _syncActiveLine();
    })..start();
    widget.player.addListener(_onPlayerChanged);
    _loadForCurrentTrack();
  }

  @override
  void didUpdateWidget(covariant LyricsImmersiveLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.player != widget.player) {
      oldWidget.player.removeListener(_onPlayerChanged);
      widget.player.addListener(_onPlayerChanged);
      _loadForCurrentTrack();
    }
  }

  void _onPlayerChanged() {
    if (_trackId(widget.player.currentTrack) != _loadedTrackId) {
      _loadForCurrentTrack();
    } else {
      _syncActiveLine();
    }
  }

  Future<void> _loadForCurrentTrack() async {
    final track = widget.player.currentTrack;
    final id = _trackId(track);
    final request = ++_request;
    _loadedTrackId = id;
    _lyrics = null;
    _loading = true;
    _activeLine.value = -1;
    _lastScrolledLine = -1;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    if (mounted) setState(() {});

    try {
      final result = await LrclibService.instance.fetch(
        deezerId: track.deezerId,
        title: track.title,
        artist: track.artist,
        album: track.album,
        duration: track.duration,
      );
      if (!mounted ||
          request != _request ||
          id != _trackId(widget.player.currentTrack)) {
        return;
      }
      setState(() {
        _lyrics = result;
        _loading = false;
      });
      _syncActiveLine(forceScroll: true);
    } catch (_) {
      if (!mounted || request != _request) return;
      setState(() {
        _lyrics = null;
        _loading = false;
      });
    }
  }

  int _findActiveLine(List<LyricsLine> lines, Duration position) {
    var low = 0;
    var high = lines.length - 1;
    var result = -1;
    final milliseconds = (position + _lyricsLeadIn).inMilliseconds;
    while (low <= high) {
      final middle = (low + high) >> 1;
      if (lines[middle].time.inMilliseconds <= milliseconds) {
        result = middle;
        low = middle + 1;
      } else {
        high = middle - 1;
      }
    }
    return result;
  }

  void _syncActiveLine({bool forceScroll = false}) {
    final lines = _lyrics?.synced;
    if (lines == null || lines.isEmpty) return;
    final next = _findActiveLine(lines, widget.player.position);
    if (next == _activeLine.value && !forceScroll) return;
    _activeLine.value = next;
    if (next >= 0) _scrollToActive(next);
  }

  void _scrollToActive(int active) {
    if (active < 0 || active == _lastScrolledLine) return;
    _lastScrolledLine = active;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      // Scroll offsets are relative to the ListView's own content. Do not
      // add the status-bar / overlay inset here: it is already outside the list.
      const contentTop = 20.0;
      final target = contentTop +
          (active * _lineExtent) -
          (_scroll.position.viewportDimension * .5);
      final offset = target
          .clamp(0.0, _scroll.position.maxScrollExtent)
          .toDouble();
      // Fixed-extent lazy rows make seeking to the active lyric cheap.
      unawaited(_scroll.animateTo(
        offset,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      ));
    });
  }

  Widget _backdrop() {
    final track = widget.player.currentTrack;
    final size = MediaQuery.sizeOf(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(
          color: Color.alphaBlend(
            track.color.withValues(alpha: .35),
            const Color(0xFF191919),
          ),
        ),
        IgnorePointer(
          child: Opacity(
            opacity: .30,
            child: ImageFiltered(
              imageFilter: ui.ImageFilter.blur(sigmaX: 54, sigmaY: 54),
              child: SizedBox.expand(
                child: FittedBox(
                  fit: BoxFit.cover,
                  child: SizedBox(
                    width: size.height,
                    height: size.height,
                    child: AlbumCover(track: track, size: size.height),
                  ),
                ),
              ),
            ),
          ),
        ),
        const ColoredBox(color: Color(0x57000000)),
      ],
    );
  }

  Widget _lyricLine(
    LyricsLine line,
    int index,
    int active,
    Duration position,
    List<LyricsLine> lines,
  ) {
    final distance = active < 0 ? 2 : (index - active).abs();
    final opacity = distance == 0 ? 1.0 : distance == 1 ? .42 : .16;
    final scale = distance == 0 ? 1.02 : distance == 1 ? .96 : .93;
    final delay = math.min(index, 12) * .018;
    final entrance = ((widget.progress - delay) / .72).clamp(0.0, 1.0).toDouble();
    var fill = index < active ? 1.0 : 0.0;
    if (index == active) {
      final startMs = line.time.inMilliseconds;
      final nextMs = index + 1 < lines.length
          ? lines[index + 1].time.inMilliseconds
          : widget.player.currentTrack.duration.inMilliseconds;
      final effectiveMs = position.inMilliseconds + _lyricsLeadIn.inMilliseconds;
      final intervalMs = (nextMs - startMs).clamp(200, 60000);
      final durationMs = math.min(intervalMs, _fallbackSweepMaxMs);
      fill = ((effectiveMs - startMs) / durationMs)
          .clamp(0.0, 1.0).toDouble();
    }

    final baseStyle = TextStyle(
      color: Colors.white,
      fontSize: distance == 0 ? 25 : 22,
      height: 1.22,
      fontWeight: distance == 0 ? FontWeight.w700 : FontWeight.w600,
    );
    final totalDuration = math.max(1, widget.player.currentPlaybackDuration.inMilliseconds);
    final seekFraction = (line.time.inMilliseconds / totalDuration).clamp(0.0, 1.0).toDouble();

    return Opacity(
      opacity: opacity * entrance,
      child: Transform.translate(
        offset: Offset(0, (1 - entrance) * 10),
        child: Transform.scale(
          scale: scale,
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: LayoutBuilder(
              builder: (context, constraints) {
                if (line.syllables.isNotEmpty) {
                  final timedSpans = line.syllables.map((syllable) {
                    final reached = position >= syllable.start;
                    return TextSpan(
                      text: syllable.text,
                      style: TextStyle(
                        color: reached ? Colors.white : const Color(0xFF777777),
                      ),
                    );
                  }).toList(growable: false);
                  return Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () => widget.player.seek(seekFraction),
                      splashColor: Colors.white10,
                      highlightColor: Colors.transparent,
                      child: SizedBox(
                        width: double.infinity,
                        child: Text.rich(
                          TextSpan(children: timedSpans),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: baseStyle,
                        ),
                      ),
                    ),
                  );
                }

                final plain = line.text;
                final painter = TextPainter(
                  text: TextSpan(text: plain, style: baseStyle),
                  textDirection: Directionality.of(context),
                  maxLines: 2,
                )..layout(maxWidth: constraints.maxWidth);
                final metrics = painter.computeLineMetrics();
                final runeOffsets = <int>[];
                var offset = 0;
                for (final rune in plain.runes) {
                  runeOffsets.add(offset);
                  offset += String.fromCharCode(rune).length;
                }
                final positions = <double>[];
                for (final runeOffset in runeOffsets) {
                  final caret = painter.getOffsetForCaret(
                    TextPosition(offset: runeOffset),
                    Rect.zero,
                  );
                  final metricIndex = metrics.indexWhere((metric) =>
                    caret.dy >= metric.baseline - metric.ascent - 1 &&
                    caret.dy <= metric.baseline + metric.descent + 1);
                  final metric = metricIndex >= 0 ? metrics[metricIndex] : (metrics.isNotEmpty ? metrics.first : null);
                  // Treat a wrapped lyric as one continuous reading line.
                  // A horizontal shader over the whole Text widget paints the
                  // same progress on every wrapped row, which makes several
                  // rows turn white simultaneously.
                  final visualLine = metricIndex < 0 ? 0 : metricIndex;
                  final withinLine = metric == null || metric.width <= 0
                      ? 0.0
                      : (caret.dx / metric.width).clamp(0.0, 1.0).toDouble();
                  positions.add(
                    ((visualLine + withinLine) / math.max(1, metrics.length))
                        .clamp(0.0, 1.0)
                        .toDouble(),
                  );
                }

                final hiddenRanges = <({int start, int end})>[];
                for (final match in RegExp(r'\([^)]*\)').allMatches(plain)) {
                  final startRune = plain.substring(0, match.start).runes.length;
                  final endRune = plain.substring(0, match.end).runes.length;
                  hiddenRanges.add((start: startRune, end: endRune));
                }
                final spans = <TextSpan>[];
                var runeIndex = 0;
                for (final rune in plain.runes) {
                  final character = String.fromCharCode(rune);
                  final x = positions.isEmpty ? 0.0 : positions[runeIndex];
                  final wave = math.sin((x * 2.4 - fill * 7.0) * math.pi) * .045;
                  ({int start, int end})? hiddenRange;
                  for (final range in hiddenRanges) {
                    if (runeIndex >= range.start && runeIndex < range.end) {
                      hiddenRange = range;
                      break;
                    }
                  }
                  final parentheticalRevealed = hiddenRange == null ||
                      index < active ||
                      (index == active && positions.isNotEmpty &&
                        positions[hiddenRange.end - 1] <= fill + wave);
                  final reached = index < active ||
                      (index == active && positions.isNotEmpty &&
                          positions[runeIndex] <= fill + wave);
                  spans.add(TextSpan(
                    text: parentheticalRevealed ? character : '',
                    style: TextStyle(
                      color: reached ? Colors.white : const Color(0xFF777777),
                    ),
                  ));
                  runeIndex++;
                }

                return Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: () => widget.player.seek(seekFraction),
                    splashColor: Colors.white10,
                    highlightColor: Colors.transparent,
                    child: SizedBox(
                      width: double.infinity,
                      child: index == active
                          ? ShaderMask(
                              blendMode: BlendMode.srcIn,
                              shaderCallback: (bounds) {
                                const feather = .12;
                                final p = fill.clamp(0.0, 1.0).toDouble();
                                final stopEnd = (p + feather).clamp(0.0, 1.0).toDouble();
                                return LinearGradient(
                                  begin: Alignment.centerLeft,
                                  end: Alignment.centerRight,
                                  colors: const [
                                    Colors.white,
                                    Colors.white,
                                    Color(0x52FFFFFF),
                                    Color(0x52FFFFFF),
                                  ],
                                  stops: [0.0, p, stopEnd, 1.0],
                                ).createShader(bounds);
                              },
                              child: Text.rich(
                                TextSpan(children: spans),
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: baseStyle,
                              ),
                            )
                          : Text.rich(
                              TextSpan(children: spans),
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: baseStyle,
                            ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _lyricsContent() {
    if (_loading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.white70,
              ),
            ),
            SizedBox(height: 16),
            Text(
              'Ищем текст песни…',
              style: TextStyle(color: Colors.white70, fontSize: 14),
            ),
          ],
        ),
      );
    }

    final lyrics = _lyrics;
    if (lyrics == null || !lyrics.hasLyrics) {
      return const Center(
        child: Text(
          'Текст песни пока недоступен',
          style: TextStyle(color: Colors.white70, fontSize: 16),
        ),
      );
    }

    if (lyrics.synced.isEmpty) {
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 18, 24, 100),
        child: Text(
          lyrics.plain ?? '',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 22,
            height: 1.65,
            fontWeight: FontWeight.w600,
          ),
        ),
      );
    }

    return ValueListenableBuilder<int>(
      valueListenable: _activeLine,
      builder: (context, active, _) => ValueListenableBuilder<Duration>(
        valueListenable: _playbackPosition,
        builder: (context, position, _) => ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (bounds) => const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.transparent,
            Colors.white,
            Colors.white,
            Colors.transparent,
          ],
          stops: [0, .12, .88, 1],
        ).createShader(bounds),
        child: ListView.builder(
          controller: _scroll,
          physics: const ClampingScrollPhysics(),
          itemExtent: _lineExtent,
          padding: EdgeInsets.fromLTRB(
            24,
            20,
            24,
            MediaQuery.sizeOf(context).height * .48,
          ),
          itemCount: lyrics.synced.length,
          itemBuilder: (context, index) => _lyricLine(
            lyrics.synced[index],
            index,
            active,
            position,
            lyrics.synced,
          ),
        ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final track = widget.player.currentTrack;
    final top = MediaQuery.paddingOf(context).top;
    return ClipRect(
      child: Transform.translate(
        // Reveal the lyrics layer from below instead of fading the whole page.
        offset: Offset(
          0,
          (1 - widget.progress) * MediaQuery.sizeOf(context).height * .72,
        ),
        child: Stack(
          fit: StackFit.expand,
        children: [
          Positioned.fill(child: _backdrop()),
          Positioned(
            top: top + 14,
            left: 82,
            right: 68,
            height: 48,
            child: Opacity(
              opacity: (widget.progress - .15).clamp(0.0, 1.0).toDouble(),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      track.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Positioned.fill(top: top + 70, child: _lyricsContent()),
          Positioned(
            top: top + 10,
            left: 12,
            width: 60,
            height: 52,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onClose,
              child: const SizedBox.expand(),
            ),
          ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    widget.player.removeListener(_onPlayerChanged);
    _positionTicker.dispose();
    _activeLine.dispose();
    _playbackPosition.dispose();
    _scroll.dispose();
    super.dispose();
  }
}
