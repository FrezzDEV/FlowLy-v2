import 'dart:math' as math;
import 'dart:ui' as ui;
import 'dart:ui' show lerpDouble;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'animated_music_player.dart' show AlbumCover;
import 'big_player_content.dart';
import 'lyrics_overlay.dart';
import 'vertical_track_label.dart';
import 'player_controller.dart';
import '../library/playlist_sheets.dart';

final GlobalKey<DraggableViewState> draggablePlayerKey =
    GlobalKey<DraggableViewState>();

/// Один виджет-карточка: мини-плеер и полный плеер — это одно и то же,
/// все размеры/позиции считаются из одного progress (0 = мини, 1 = полный).
class DraggableView extends StatefulWidget {
  const DraggableView({
    super.key,
    this.onOpenStateChanged,
  });

  final ValueChanged<bool>? onOpenStateChanged;

  @override
  State<DraggableView> createState() => DraggableViewState();
}

class DraggableViewState extends State<DraggableView>
    with TickerProviderStateMixin {
  static const double _miniHeight = 56;
  static const double _miniMargin = 0;
  static const double _miniRadius = 12;
  static const double _navBarHeight = 54; // высота NavigationBar в app.dart
  static const Duration _transitionDuration = Duration(milliseconds: 260);

  late final AnimationController _progress;
  late final AnimationController _lyricsProgress;
  bool _lyricsGestureActive = false;
  bool _lyricsOpen = false;
  final PlayerController _player = PlayerController.instance;

  bool get isOpen => _progress.value > 0.5;

  @override
  void initState() {
    super.initState();
    _progress = AnimationController(vsync: this, value: 0);
    _lyricsProgress = AnimationController(vsync: this, duration: _transitionDuration);
  }

  @override
  void dispose() {
    _progress.dispose();
    _lyricsProgress.dispose();
    super.dispose();
  }

  Future<void> _animateController(
    AnimationController controller,
    double target, {
    VoidCallback? onCompleted,
  }) async {
    controller.stop();
    try {
      await controller.animateTo(
        target,
        duration: _transitionDuration,
        curve: Curves.easeOutCubic,
      ).orCancel;
      if (mounted) onCompleted?.call();
    } on TickerCanceled {
      // A newer gesture or command has taken control of this transition.
    }
  }

  Future<void> open() async {
    if (!mounted || _lyricsProgress.value > 0.01) return;
    widget.onOpenStateChanged?.call(true);
    await _animateController(_progress, 1);
  }

  Future<void> close() async {
    if (!mounted || _lyricsProgress.value > 0.01) return;
    await _animateController(
      _progress,
      0,
      onCompleted: () => widget.onOpenStateChanged?.call(false),
    );
  }

  Future<void> openLyrics() async {
    if (!mounted || _progress.value < .5) return;
    _lyricsOpen = true;
    await _animateController(_lyricsProgress, 1);
  }

  Future<void> closeLyrics() async {
    if (!mounted || _lyricsProgress.value <= 0) return;
    _lyricsOpen = false;
    await _animateController(_lyricsProgress, 0);
  }

  void _updateLyricsDrag(double delta) {
    if (!mounted) return;
    _lyricsGestureActive = true;
    _lyricsProgress.stop();
    final range = MediaQuery.sizeOf(context).height * .78;
    if (range > 0) {
      _lyricsProgress.value =
          (_lyricsProgress.value - delta / range).clamp(0.0, 1.0).toDouble();
    }
  }

  Future<void> _endLyricsDrag(double velocity) async {
    if (!mounted) {
      _lyricsGestureActive = false;
      return;
    }
    final target = velocity.abs() > 420
        ? (velocity < 0 ? 1.0 : 0.0)
        : (_lyricsProgress.value > .35 ? 1.0 : 0.0);
    _lyricsGestureActive = false;
    _lyricsOpen = target == 1;
    await _animateController(_lyricsProgress, target);
  }

  void _onDragUpdate(DragUpdateDetails details) {
    final delta = details.primaryDelta ?? 0;
    if (_lyricsProgress.value > 0 ||
        (_progress.value > .5 && delta < 0)) {
      _updateLyricsDrag(delta);
      return;
    }
    final range = MediaQuery.sizeOf(context).height - _miniHeight;
    if (range <= 0) return;
    _progress.stop();
    _progress.value =
        (_progress.value - delta / range).clamp(0.0, 1.0).toDouble();
  }

  Future<void> _onDragEnd(DragEndDetails details) async {
    if (_lyricsGestureActive) {
      await _endLyricsDrag(details.primaryVelocity ?? 0);
      return;
    }
    final velocity = details.primaryVelocity ?? 0;
    final target = velocity.abs() > 600
        ? (velocity < 0 ? 1.0 : 0.0)
        : (_progress.value > .5 ? 1.0 : 0.0);
    if (target == 1) {
      await open();
    } else {
      await close();
    }
  }

  double _remap(double value, double start, double end) =>
      ((value - start) / (end - start)).clamp(0.0, 1.0).toDouble();

  Widget _demoTintedCover(PlayerTrack track, double size) => Stack(
        fit: StackFit.expand,
        children: [
          AlbumCover(track: track, size: size),
          // DEMO ONLY: remove this tint line at release when final cover art is ready.
          ColoredBox(color: track.color.withValues(alpha: .12)),
        ],
      );

  @override
  Widget build(BuildContext context) {
    return DefaultTextStyle.merge(
      style: const TextStyle(
        fontFamily: 'Roboto',
        fontFamilyFallback: ['sans-serif'],
        letterSpacing: 0,
        decoration: TextDecoration.none,
        decorationColor: Colors.transparent,
      ),
      child: AnimatedBuilder(
        animation: Listenable.merge([_progress, _lyricsProgress, _player]),
      builder: (context, _) {
        final track = _player.currentTrack;
        if (track.title.isEmpty) return const SizedBox.shrink();
        final size = MediaQuery.sizeOf(context);
        final safeTop = MediaQuery.paddingOf(context).top;
        final safeBottom = MediaQuery.paddingOf(context).bottom;
        final t = _progress.value;
        final lyricsT = _lyricsProgress.value;
        final expandedArtSize = lerpDouble(40, size.width * 0.72, t)!;
        final expandedArtTop = lerpDouble(8, safeTop + 90, t)!;
        final expandedArtLeft = lerpDouble(8, (size.width - expandedArtSize) / 2, t)!;
        final artSize = lerpDouble(expandedArtSize, 48, lyricsT)!;
        final artTop = lerpDouble(expandedArtTop, safeTop + 12, lyricsT)!;
        final artLeft = lerpDouble(expandedArtLeft, 20, lyricsT)!;
        final cardWidth = size.width - lerpDouble(_miniMargin * 2, 0, t)!;
        final cardHeight = lerpDouble(_miniHeight, size.height, t)!;
        final bottomMargin =
            lerpDouble(_navBarHeight + safeBottom, 0, t)!;
        final radius = lerpDouble(_miniRadius, 0, t)!;

        final playerBackground = Color.alphaBlend(
          track.color.withValues(alpha: .35),
          const Color(0xFF191919),
        );
        final miniOpacity = 1 - _remap(t, 0, 0.3);
        final expandedOpacity = _remap(t, 0.3, 1);

        return Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: EdgeInsets.only(bottom: bottomMargin),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              // Every part of the mini-player bar opens the full player;
              // child controls keep their own tap handlers.
              onTap: () {
                if (_progress.value < 0.5) open();
              },
              onVerticalDragUpdate: _onDragUpdate,
              onVerticalDragEnd: _onDragEnd,
              child: Container(
                width: cardWidth,
                height: cardHeight,
                clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: playerBackground,
                borderRadius: BorderRadius.vertical(top: Radius.circular(radius)),
              ),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: IgnorePointer(
                      child: Opacity(
                        opacity: expandedOpacity * .30,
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
                  ),
                  if (expandedOpacity > 0)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: ColoredBox(
                          color: Colors.black.withValues(alpha: .34 * expandedOpacity),
                        ),
                      ),
                    ),
                  if (lyricsT > 0)
                    Positioned.fill(
                      child: IgnorePointer(
                        ignoring: lyricsT < .45,
                        child: LyricsImmersiveLayer(
                          player: _player, progress: lyricsT, onClose: closeLyrics,
                          onDragUpdate: _updateLyricsDrag, onDragEnd: _endLyricsDrag,
                        ),
                      ),
                    ),
                  Positioned(
                    top: artTop,
                    left: artLeft,
                    width: artSize,
                    height: artSize,
                    child: ClipRRect(
                      clipBehavior: Clip.antiAliasWithSaveLayer,
                      borderRadius: BorderRadius.circular(
                        lerpDouble(lerpDouble(3.2, 28, t)!, 10, lyricsT)!,
                      ),
                      child: _demoTintedCover(track, artSize),
                    ),
                  ),
                  Positioned(
                    left: 56,
                    right: 100,
                    top: 0,
                    height: _miniHeight,
                    child: Opacity(
                      opacity: miniOpacity,
                      child: IgnorePointer(
                        ignoring: t > 0.3,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: open,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              VerticalTrackLabel(
                                key: const ValueKey('mini-title-label'),
                                text: track.title,
                                trackKey: '${track.title}|${track.artist}',
                                height: 19,
                                duration: const Duration(milliseconds: 190),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              VerticalTrackLabel(
                                key: const ValueKey('mini-artist-label'),
                                text: track.artist,
                                trackKey: '${track.title}|${track.artist}',
                                height: 17,
                                duration: const Duration(milliseconds: 210),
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
                  ),
                  Positioned(
                    right: 48,
                    top: 0,
                    height: _miniHeight,
                    child: Opacity(
                      opacity: miniOpacity,
                      child: IgnorePointer(
                        ignoring: t > 0.3,
                        child: _ActionButton(
                          icon: _player.isPlaying
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          onTap: _player.togglePlay,
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    right: 4,
                    top: 0,
                    height: _miniHeight,
                    child: Opacity(
                      opacity: miniOpacity,
                      child: IgnorePointer(
                        ignoring: t > 0.3,
                        child: _ActionButton(
                          icon: Icons.skip_next_rounded,
                          onTap: _player.next,
                        ),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: IgnorePointer(
                      ignoring: t < 0.5,
                      child: Opacity(
                        opacity: expandedOpacity,
                        child: Offstage(
                          offstage: t < 0.3,
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(
                              24,
                              artTop + artSize + 32,
                              24,
                              16,
                            ),
                            child: Opacity(
                              opacity: 1 - lyricsT,
                              child: IgnorePointer(
                                ignoring: lyricsT > .25,
                                child: BigPlayerContent(
                                  player: _player, active: t > .5,
                                  onOpenLyrics: openLyrics,
                                  onLyricsDragUpdate: _updateLyricsDrag,
                                  onLyricsDragEnd: _endLyricsDrag,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (t >= 0.3)
                    Positioned(
                      top: safeTop + 8,
                      left: 8,
                      child: IgnorePointer(
                        ignoring: t < 0.5 || lyricsT > 0.01,
                        child: Opacity(
                          opacity: expandedOpacity * (1 - lyricsT),
                          child: _ActionButton(
                            icon: Icons.keyboard_arrow_down_rounded,
                            size: 48,
                            onTap: close,
                          ),
                        ),
                      ),
                    ),
                  if (t >= 0.3)
                    Positioned(
                      top: safeTop + 16,
                      left: 64,
                      right: 64,
                      child: IgnorePointer(
                        ignoring: t < 0.5,
                        child: Opacity(
                          opacity: expandedOpacity * (1 - lyricsT),
                          child: const Center(
                            child: Text(
                              'Сейчас играет',
                              maxLines: 1,
                              style: TextStyle(
                                color: Colors.white70,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (t >= 0.3)
                    Positioned(
                      top: safeTop + 8,
                      right: 8,
                      child: IgnorePointer(
                        ignoring: t < 0.5,
                        child: Opacity(
                          opacity: expandedOpacity,
                          child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            if (_lyricsOpen) {
                              closeLyrics();
                            } else {
                              showSaveTrackToPlaylistSheet(context, track);
                            }
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            width: 48, height: 48,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: .16 * lyricsT),
                              shape: BoxShape.circle,
                            ),
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                Opacity(
                                  opacity: 1 - lyricsT,
                                  child: Transform.rotate(
                                    angle: math.pi / 2,
                                    child: const Icon(
                                      Icons.more_horiz_rounded,
                                      color: Colors.white,
                                      size: 23,
                                    ),
                                  ),
                                ),
                                Opacity(
                                  opacity: lyricsT,
                                  child: const Icon(
                                    Icons.chevron_right_rounded,
                                    color: Colors.white,
                                    size: 27,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
        },
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.icon,
    required this.onTap,
    this.size = 44,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        width: size,
        height: size,
        child: Center(
          child: Icon(
            icon,
            color: onTap == null ? Colors.white24 : Colors.white,
            size: size * 0.6,
          ),
        ),
      ),
    );
  }
}


/// Reveals the incoming track cover from a circle growing below the artwork.
class _TrackCircleRevealClipper extends CustomClipper<Path> {
  const _TrackCircleRevealClipper({required this.t, required this.forward});

  final double t;
  final bool forward;

  @override
  Path getClip(Size size) {
    // Start clearly inside the cover, not on its clipped corner.
    final center = Offset(
      size.width * (forward ? .82 : .18),
      size.height * .82,
    );
    return Path()
      ..addOval(
        Rect.fromCircle(
          center: center,
          radius: size.width * 1.65 * t,
        ),
      );
  }

  @override
  bool shouldReclip(covariant _TrackCircleRevealClipper oldClipper) =>
      oldClipper.t != t || oldClipper.forward != forward;
}
