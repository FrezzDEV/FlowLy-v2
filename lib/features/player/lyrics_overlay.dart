import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../core/data/lyrics/lrclib_service.dart';
import 'player_controller.dart';

class LyricsImmersiveLayer extends StatefulWidget {
  const LyricsImmersiveLayer({
    super.key,
    required this.player,
    required this.progress,
    required this.onClose,
    required this.onDragUpdate,
    required this.onDragEnd,
  });

  final PlayerController player;
  final double progress;
  final VoidCallback onClose;
  final ValueChanged<double> onDragUpdate;
  final ValueChanged<double> onDragEnd;

  @override
  State<LyricsImmersiveLayer> createState() => _LyricsImmersiveLayerState();
}

class _LyricsImmersiveLayerState extends State<LyricsImmersiveLayer>
    with TickerProviderStateMixin {
  late final AnimationController _breath;
  late final Ticker _positionTicker;
  final ValueNotifier<double> _seconds = ValueNotifier<double>(0);
  final ScrollController _scroll = ScrollController();
  final Map<int, GlobalKey> _lineKeys = <int, GlobalKey>{};
  TrackLyrics? _lyrics;
  bool _loading = true;
  String? _loadedTrackId;
  int _activeLine = -1;
  int _request = 0;
  double _topOverscroll = 0;
  Color _coverAccent = const Color(0xFFE6008D);
  Color _coverAccentSecondary = const Color(0xFF6D28D9);

  String _trackId(PlayerTrack track) =>
      track.deezerId?.toString() ?? '${track.title}|${track.artist}';

  @override
  void initState() {
    super.initState();
    _breath = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 14),
    )..repeat(reverse: true);
    _positionTicker = createTicker((_) {
      final next = widget.player.position.inMilliseconds / 1000.0;
      if ((next - _seconds.value).abs() > .012) _seconds.value = next;
    })..start();
    widget.player.addListener(_onPlayerChanged);
    _loadForCurrentTrack();
    unawaited(_loadCoverPalette());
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
    }
  }

  Future<void> _loadForCurrentTrack() async {
    final track = widget.player.currentTrack;
    final id = _trackId(track);
    unawaited(_loadCoverPalette(track));
    final request = ++_request;
    _loadedTrackId = id;
    _lyrics = null;
    _loading = true;
    _activeLine = -1;
    _lineKeys.clear();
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
      if (!mounted || request != _request || id != _trackId(widget.player.currentTrack)) return;
      setState(() {
        _lyrics = result;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || request != _request) return;
      setState(() {
        _lyrics = null;
        _loading = false;
      });
    }
  }

  Future<void> _loadCoverPalette([PlayerTrack? source]) async {
    final track = source ?? widget.player.currentTrack;
    final url = track.imageUrl;
    if (url == null || url.isEmpty) return;
    final trackId = _trackId(track);
    try {
      final response = await NetworkAssetBundle(Uri.parse(url)).load(url);
      final codec = await ui.instantiateImageCodec(
        response.buffer.asUint8List(),
        targetWidth: 24,
        targetHeight: 24,
      );
      try {
        final frame = await codec.getNextFrame();
        try {
          final bytes = await frame.image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          );
          if (bytes == null) return;
          var red = 0;
          var green = 0;
          var blue = 0;
          var count = 0;
          for (var offset = 0; offset < bytes.lengthInBytes; offset += 16) {
            if (bytes.getUint8(offset + 3) < 128) continue;
            red += bytes.getUint8(offset);
            green += bytes.getUint8(offset + 1);
            blue += bytes.getUint8(offset + 2);
            count++;
          }
          if (count == 0) return;
          final sampled = Color.fromARGB(
            255,
            (red / count).round(),
            (green / count).round(),
            (blue / count).round(),
          );
          final hsl = HSLColor.fromColor(sampled);
          final vivid = hsl
              .withSaturation(math.max(.58, hsl.saturation).toDouble())
              .withLightness(.46)
              .toColor();
          if (!mounted || trackId != _trackId(widget.player.currentTrack)) return;
          setState(() {
            _coverAccent = Color.lerp(
              vivid,
              const Color(0xFFE6008D),
              .32,
            )!;
            _coverAccentSecondary = Color.lerp(
              vivid,
              const Color(0xFF6D28D9),
              .58,
            )!;
          });
        } finally {
          frame.image.dispose();
        }
      } finally {
        codec.dispose();
      }
    } catch (_) {
      // Keep the Cadillac-inspired fuchsia/violet palette if artwork is offline.
    }
  }

  List<double> _hueRotationMatrix(double angle) {
    final cosine = math.cos(angle);
    final sine = math.sin(angle);
    return [
      .213 + cosine * .787 - sine * .213,
      .715 - cosine * .715 - sine * .715,
      .072 - cosine * .072 + sine * .928, 0, 0,
      .213 - cosine * .213 + sine * .143,
      .715 + cosine * .285 + sine * .140,
      .072 - cosine * .072 - sine * .283, 0, 0,
      .213 - cosine * .213 - sine * .787,
      .715 - cosine * .715 + sine * .715,
      .072 + cosine * .928 + sine * .072, 0, 0,
      0, 0, 0, 1, 0,
    ];
  }

  List<double> _saturationMatrix(double saturation) => [
    .213 + .787 * saturation,
    .715 - .715 * saturation,
    .072 - .072 * saturation, 0, 0,
    .213 - .213 * saturation,
    .715 + .285 * saturation,
    .072 - .072 * saturation, 0, 0,
    .213 - .213 * saturation,
    .715 - .715 * saturation,
    .072 + .928 * saturation, 0, 0,
    0, 0, 0, 1, 0,
  ];

  void _scrollToActive(int active) {
    if (active < 0 || active == _activeLine) return;
    _activeLine = active;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final target = _lineKeys[active]?.currentContext;
      if (target == null) return;
      unawaited(Scrollable.ensureVisible(
        target,
        alignment: .355,
        alignmentPolicy: ScrollPositionAlignmentPolicy.explicit,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      ));
    });
  }

  Widget _backdrop() => AnimatedBuilder(
    animation: _breath,
    builder: (context, _) {
      final pulse = Curves.easeInOutSine.transform(_breath.value);
      final hueAngle = pulse * 14 * math.pi / 180;
      return Transform.scale(
        scale: ui.lerpDouble(1.18, 1.08, widget.progress)! + pulse * .012,
        child: ColorFiltered(
          colorFilter: ui.ColorFilter.matrix(_saturationMatrix(1.55)),
          child: ColorFiltered(
            colorFilter: ui.ColorFilter.matrix(_hueRotationMatrix(hueAngle)),
            child: ImageFiltered(
              imageFilter: ui.ImageFilter.blur(sigmaX: 60, sigmaY: 60),
              child: Stack(
            fit: StackFit.expand,
            children: [
              const ColoredBox(color: Color(0xFF1A0D2E)),
              Positioned(
                left: -100 + pulse * 24,
                top: -90 + pulse * 18,
                width: 390,
                height: 470,
                child: DecoratedBox(decoration: BoxDecoration(
                  gradient: RadialGradient(colors: [
                    _coverAccent.withValues(alpha: .76),
                    _coverAccent.withValues(alpha: 0),
                  ]),
                )),
              ),
              Positioned(
                right: -130 - pulse * 20,
                bottom: -80 + pulse * 14,
                width: 430,
                height: 470,
                child: DecoratedBox(decoration: BoxDecoration(
                  gradient: RadialGradient(colors: [
                    _coverAccentSecondary.withValues(alpha: .82),
                    _coverAccentSecondary.withValues(alpha: 0),
                  ]),
                )),
              ),
              Positioned(
                left: -40, right: -40, bottom: -100, height: 380,
                child: DecoratedBox(decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(0, .8),
                    colors: [
                      const Color(0xFF0F172A).withValues(alpha: .96),
                      const Color(0xFF0F172A).withValues(alpha: 0),
                    ],
                  ),
                )),
              ),
            ],
              ),
            ),
          ),
        ),
      );
    },
  );

  Widget _lyricLine(LyricsLine line, int index, int active) {
    final distance = active < 0 ? 2 : (index - active).abs();
    final opacity = distance == 0 ? 1.0 : distance == 1 ? .66 : distance == 2 ? .46 : .28;
    final blur = distance == 1 ? .4 : distance >= 3 ? 1.2 : 0.0;
    final scale = distance == 0 ? 1.04 : distance == 1 ? .99 : .96;
    final delay = math.min(index, 12) * .018;
    final entrance = ((widget.progress - delay) / .72).clamp(0.0, 1.0).toDouble();
    final key = _lineKeys.putIfAbsent(index, GlobalKey.new);
    return Opacity(
      opacity: opacity * entrance,
      child: Transform.translate(
        offset: Offset(0, (1 - entrance) * 12),
        child: Transform.scale(
          scale: scale,
          alignment: Alignment.centerLeft,
          child: Padding(
            key: key,
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: ImageFiltered(
              imageFilter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
              child: Text(
                line.text,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: distance == 0 ? 25 : 22,
                  height: 1.22,
                  fontWeight: distance == 0 ? FontWeight.w700 : FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _lyricsContent(double topInset) {
    if (_loading) {
      return const Center(child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white70)),
          SizedBox(height: 16),
          Text('Ищем текст песни…', style: TextStyle(color: Colors.white70, fontSize: 14)),
        ],
      ));
    }
    final lyrics = _lyrics;
    if (lyrics == null || !lyrics.hasLyrics) {
      return const Center(child: Text(
        'Текст песни пока недоступен',
        style: TextStyle(color: Colors.white70, fontSize: 16),
      ));
    }
    if (lyrics.synced.isEmpty) {
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 18, 24, 100),
        child: Text(lyrics.plain ?? '', style: const TextStyle(
          color: Colors.white, fontSize: 22, height: 1.65, fontWeight: FontWeight.w600,
        )),
      );
    }
    return ValueListenableBuilder<double>(
      valueListenable: _seconds,
      builder: (context, seconds, _) {
        final active = lyrics.synced.lastIndexWhere(
          (line) => line.time.inMilliseconds <= seconds * 1000,
        );
        _scrollToActive(active);
        return ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (bounds) => const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.transparent, Colors.white, Colors.white, Colors.transparent],
            stops: [0, .12, .88, 1],
          ).createShader(bounds),
          child: NotificationListener<OverscrollNotification>(
            onNotification: (notification) {
              if (notification.metrics.extentBefore <= 0 && notification.overscroll < 0) {
                _topOverscroll += -notification.overscroll;
                if (_topOverscroll > 34) {
                  _topOverscroll = 0;
                  widget.onClose();
                }
              } else {
                _topOverscroll = 0;
              }
              return false;
            },
            child: ListView(
              controller: _scroll,
              physics: const BouncingScrollPhysics(),
              padding: EdgeInsets.fromLTRB(24, topInset + 100, 24, MediaQuery.sizeOf(context).height * .48),
              children: List<Widget>.generate(
                lyrics.synced.length,
                (index) => _lyricLine(lyrics.synced[index], index, active),
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final track = widget.player.currentTrack;
    final top = MediaQuery.paddingOf(context).top;
    return Opacity(
      opacity: widget.progress,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(child: _backdrop()),
          Positioned(
            top: top + 14, left: 82, right: 68, height: 48,
            child: Opacity(
              opacity: (widget.progress - .15).clamp(0.0, 1.0).toDouble(),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w700)),
                    Text(track.artist, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white70, fontSize: 12)),
                  ],
                ),
              ),
            ),
          ),
          Positioned.fill(top: top + 70, child: _lyricsContent(top)),
          Positioned(
            left: 24, right: 24, bottom: MediaQuery.paddingOf(context).bottom + 18,
            child: Opacity(
              opacity: ((widget.progress - .48) / .52).clamp(0.0, 1.0).toDouble(),
              child: ValueListenableBuilder<double>(
                valueListenable: _seconds,
                builder: (context, seconds, _) {
                  final duration = math.max(1, widget.player.currentPlaybackDuration.inMilliseconds);
                  return ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      value: (seconds * 1000 / duration).clamp(0.0, 1.0).toDouble(),
                      minHeight: 2,
                      backgroundColor: Colors.white24,
                      valueColor: const AlwaysStoppedAnimation(Colors.white),
                    ),
                  );
                },
              ),
            ),
          ),
          Positioned(
            top: top + 10, left: 12, width: 60, height: 52,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onClose,
              onVerticalDragUpdate: (details) => widget.onDragUpdate(details.primaryDelta ?? 0),
              onVerticalDragEnd: (details) => widget.onDragEnd(details.primaryVelocity ?? 0),
              child: const SizedBox.expand(),
            ),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    widget.player.removeListener(_onPlayerChanged);
    _positionTicker.dispose();
    _breath.dispose();
    _seconds.dispose();
    _scroll.dispose();
    super.dispose();
  }
}
