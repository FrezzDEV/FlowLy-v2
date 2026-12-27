import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/data/metadata/track_metadata.dart';
import 'core/theme/flowly_accent.dart';

import 'features/home/home_screen.dart';
import 'features/search/search_screen.dart';
import 'features/library/library_screen.dart';
import 'features/settings/artist_onboarding.dart';
import 'features/settings/settings_screen.dart';
import 'features/player/draggable_player.dart';
import 'features/player/player_controller.dart';
import 'features/player/track_backdrop.dart';
import 'core/settings/playback_settings.dart';

class FlowLyApp extends StatelessWidget {
  const FlowLyApp({super.key, this.askForArtists = false});

  /// Set on the first launch.
  final bool askForArtists;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Color>(
        valueListenable: FlowLyAccent.listenable,
        builder: (context, accent, _) {
          const background = Color(0xFF08090B);
          return MaterialApp(
            title: 'FlowLy',
            debugShowCheckedModeBanner: false,
            theme: ThemeData(
              brightness: Brightness.dark,
              scaffoldBackgroundColor: background,
              colorScheme: ColorScheme.fromSeed(
                seedColor: accent,
                brightness: Brightness.dark,
              ).copyWith(
                primary: accent,
                onPrimary: accent.computeLuminance() > .55
                    ? const Color(0xFF08090B)
                    : Colors.white,
                secondary: accent,
                onSecondary: accent.computeLuminance() > .55
                    ? const Color(0xFF08090B)
                    : Colors.white,
                tertiary: accent,
                onTertiary: accent.computeLuminance() > .55
                    ? const Color(0xFF08090B)
                    : Colors.white,
                primaryContainer: accent.withValues(alpha: .18),
                secondaryContainer: accent.withValues(alpha: .18),
                surfaceTint: Colors.transparent,
              ),
              sliderTheme: SliderThemeData(
                activeTrackColor: accent,
                inactiveTrackColor: const Color(0xFF383A40),
                secondaryActiveTrackColor: const Color(0xFF383A40),
                // Keep the thumb dark even when the selected accent is white.
                thumbColor: Colors.black,
                overlayColor: Colors.transparent,
                trackHeight: 3,
              ),
              filledButtonTheme: FilledButtonThemeData(
                style: FilledButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: accent.computeLuminance() > .55
                      ? const Color(0xFF08090B)
                      : Colors.white,
                ),
              ),
              textButtonTheme: TextButtonThemeData(
                style: TextButton.styleFrom(foregroundColor: accent),
              ),
              outlinedButtonTheme: OutlinedButtonThemeData(
                style: OutlinedButton.styleFrom(
                  foregroundColor: accent,
                  side: const BorderSide(color: Colors.white24),
                ),
              ),
              textSelectionTheme: TextSelectionThemeData(
                cursorColor: accent,
                selectionColor: accent.withValues(alpha: .28),
                selectionHandleColor: accent,
              ),
              switchTheme: SwitchThemeData(
                // Keep the thumb and track visually distinct. With a white
                // accent, using the accent for both makes the whole switch
                // look like one solid white pill.
                thumbColor: WidgetStateProperty.resolveWith<Color?>((states) {
                  if (states.contains(WidgetState.disabled)) {
                    return const Color(0xFF55585F);
                  }
                  if (states.contains(WidgetState.selected)) {
                    return accent.computeLuminance() > .55
                        ? const Color(0xFF111216)
                        : Colors.white;
                  }
                  return const Color(0xFFB8BBC2);
                }),
                trackColor: WidgetStateProperty.resolveWith<Color?>((states) {
                  if (states.contains(WidgetState.disabled)) {
                    return const Color(0xFF202126);
                  }
                  return states.contains(WidgetState.selected)
                      ? accent
                      : const Color(0xFF303238);
                }),
                trackOutlineColor:
                    WidgetStateProperty.resolveWith<Color?>((states) {
                  if (states.contains(WidgetState.selected)) {
                    return accent;
                  }
                  return const Color(0xFF565960);
                }),
                overlayColor:
                    const WidgetStatePropertyAll(Colors.transparent),
              ),
              useMaterial3: true,
              pageTransitionsTheme: const PageTransitionsTheme(
                builders: {
                  TargetPlatform.android: _NoPageTransitionsBuilder(),
                  TargetPlatform.iOS: _NoPageTransitionsBuilder(),
                  TargetPlatform.fuchsia: _NoPageTransitionsBuilder(),
                  TargetPlatform.linux: _NoPageTransitionsBuilder(),
                  TargetPlatform.macOS: _NoPageTransitionsBuilder(),
                  TargetPlatform.windows: _NoPageTransitionsBuilder(),
                },
              ),
              fontFamily: 'Roboto',
              splashFactory: NoSplash.splashFactory,
              splashColor: Colors.transparent,
              highlightColor: Colors.transparent,
              hoverColor: Colors.transparent,
              focusColor: Colors.transparent,
              navigationBarTheme: const NavigationBarThemeData(
                indicatorColor: Colors.transparent,
                overlayColor: WidgetStatePropertyAll(Colors.transparent),
                labelTextStyle: WidgetStatePropertyAll(
                  TextStyle(fontSize: 10, height: 1),
                ),
                labelBehavior: NavigationDestinationLabelBehavior.alwaysHide,
              ),
              iconButtonTheme: const IconButtonThemeData(
                style: ButtonStyle(
                  overlayColor: WidgetStatePropertyAll(Colors.transparent),
                  splashFactory: NoSplash.splashFactory,
                ),
              ),
            ),
            home: AppShell(askForArtists: askForArtists),
          );
        },
      );
}

class AppShell extends StatefulWidget {
  const AppShell({super.key, this.askForArtists = false});

  final bool askForArtists;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _selected = 0;
  late final ValueNotifier<int> _selectedTab = ValueNotifier<int>(_selected);
  final GlobalKey<NavigatorState> _contentNavigatorKey =
      GlobalKey<NavigatorState>();
  final GlobalKey<SearchScreenState> _searchScreenKey =
      GlobalKey<SearchScreenState>();

  late final List<Widget> _pages = [
    const HomeScreen(),
    SearchScreen(key: _searchScreenKey),
    const LibraryScreen(),
    const SettingsScreen(),
  ];

  @override
  void initState() {
    super.initState();
    PlaybackSettings.instance.load();
    if (widget.askForArtists) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) showArtistOnboarding(context);
      });
    }
  }

  @override
  void dispose() {
    _selectedTab.dispose();
    super.dispose();
  }

  Future<void> _openCurrentArtist(ArtistCredit tapped) async {
    final track = PlayerController.instance.currentTrack;
    final artist = await TrackMetadataService.instance.resolveArtist(tapped);
    if (!mounted) return;
    _selectTab(1);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _searchScreenKey.currentState?.openArtistFromPlayer(track, artist);
    });
  }

  /// The part of the mini player's picture that lies behind the bottom bar.
  Widget _barBackdrop(
    BuildContext context,
    PlayerTrack track,
    double t,
    double barHeight,
  ) {
    final card = lerpDouble(
      miniPlayerHeight,
      MediaQuery.sizeOf(context).height,
      t,
    )!;
    return TrackBackdrop(
      track: track,
      spanHeight: card + barHeight * (1 - t),
      spanTop: card,
    );
  }

  void _selectTab(int index) {
    if (index == _selected && index == 1) {
      _searchScreenKey.currentState?.showHistory();
      return;
    }
    _contentNavigatorKey.currentState?.popUntil((route) => route.isFirst);
    setState(() => _selected = index);
    _selectedTab.value = index;
  }

  /// Back closes the topmost thing: the lyrics, the big player, a screen,
  /// the search, the tab, and only then the app.
  void _handleSystemBack(bool didPop) {
    if (didPop) return;
    if (draggablePlayerKey.currentState?.handleSystemBack() ?? false) return;
    final navigator = _contentNavigatorKey.currentState;
    if (navigator?.canPop() == true) {
      navigator!.pop();
      return;
    }
    if (_selected == 1 &&
        (_searchScreenKey.currentState?.handleSystemBack() ?? false)) {
      return;
    }
    if (_selected != 0) {
      _selectTab(0);
      return;
    }
    SystemNavigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    return PopScope<void>(
      // The screens live in a nested navigator, so Back is handled here.
      canPop: false,
      onPopInvokedWithResult: (didPop, result) => _handleSystemBack(didPop),
      child: Stack(
      children: [
        Scaffold(
          // The mini player floats over the content just above the navigation
          // bar, so the content has to end where it begins.
          body: AnimatedBuilder(
            animation: PlayerController.instance,
            builder: (_, child) => Padding(
              padding: EdgeInsets.only(
                bottom: keyboardOpen ||
                        PlayerController.instance.currentTrack.title.isEmpty
                    ? 0
                    : miniPlayerHeight,
              ),
              child: child,
            ),
            child: Navigator(
              key: _contentNavigatorKey,
              onGenerateRoute: (_) => MaterialPageRoute<void>(
                builder: (_) => ValueListenableBuilder<int>(
                  valueListenable: _selectedTab,
                  builder: (context, selected, child) => IndexedStack(
                    index: selected,
                    children: _pages,
                  ),
                ),
              ),
            ),
          ),
          bottomNavigationBar: AnimatedBuilder(
            animation: Listenable.merge(
              [PlayerController.instance, PlaybackSettings.instance],
            ),
            builder: (context, _) {
              final track = PlayerController.instance.currentTrack;
              final filled =
                  PlaybackSettings.instance.barFill && track.title.isNotEmpty;
              final bar = SafeArea(
                top: false,
                child: NavigationBar(
                  height: 54,
                  labelBehavior: NavigationDestinationLabelBehavior.alwaysHide,
                  selectedIndex: _selected,
                  onDestinationSelected: _selectTab,
                  backgroundColor:
                      filled ? Colors.transparent : const Color(0xFF101114),
                  elevation: 0,
                  indicatorColor: Colors.transparent,
                  destinations: [
                    NavigationDestination(
                      icon: Icon(Icons.home_rounded, size: 24, color: _selected == 0 ? Colors.white : const Color(0xFF8E8E8E)),
                      selectedIcon: Icon(Icons.home_rounded, size: 26, color: Colors.white),
                      label: 'Главная',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.search_rounded, size: 24, color: _selected == 1 ? Colors.white : const Color(0xFF8E8E8E)),
                      selectedIcon: Icon(Icons.search_rounded, size: 26, color: Colors.white),
                      label: 'Поиск',
                    ),
                    NavigationDestination(
                      icon: _LibraryNavIcon(color: Color(0xFF8E8E8E)),
                      selectedIcon: _LibraryNavIcon(color: Colors.white),
                      label: 'Библиотека',
                    ),
                    NavigationDestination(
                      // The settings destination stays white regardless of
                      // the user-selected app accent color.
                      icon: Icon(
                        Icons.settings_outlined,
                        size: 24,
                        color: _selected == 3 ? Colors.white : const Color(0xFF8E8E8E),
                      ),
                      selectedIcon: Icon(
                        Icons.settings_rounded,
                        size: 26,
                        color: Colors.white,
                      ),
                      label: 'Настройки',
                    ),
                  ],
                ),
              );
              final barHeight = 54 + MediaQuery.paddingOf(context).bottom;
              return ValueListenableBuilder<double>(
                valueListenable: playerExpansion,
                // Leaves downwards together with the bottom of the player.
                builder: (context, t, _) => FractionalTranslation(
                  key: const ValueKey('bottom-bar'),
                  translation: Offset(0, t),
                  child: !filled
                      ? bar
                      : ClipRect(
                          key: const ValueKey('nav-fill'),
                          child: ColoredBox(
                            color: trackBackdropColor(track),
                            child: Stack(
                              children: [
                                Positioned.fill(
                                  child: _barBackdrop(context, track, t, barHeight),
                                ),
                                bar,
                              ],
                            ),
                          ),
                        ),
                ),
              );
            },
          ),
        ),
        DraggableView(
          key: draggablePlayerKey,
          onOpenArtist: _openCurrentArtist,
        ),
      ],
      ),
    );
  }
}

/// A page transition builder that swaps pages immediately without
/// a swipe, zoom, fade, or platform-specific tint.
class _NoPageTransitionsBuilder extends PageTransitionsBuilder {
  const _NoPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => child;
}

/// Custom "Your Library" waveform-like glyph from the original FlowLy app.
class _LibraryNavIcon extends StatelessWidget {
  const _LibraryNavIcon({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 24,
        height: 24,
        child: CustomPaint(painter: _LibraryNavPainter(color)),
      );
}

class _LibraryNavPainter extends CustomPainter {
  const _LibraryNavPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final centerY = 12.0;
    canvas.drawLine(Offset(3, centerY - 7), Offset(3, centerY + 7), paint);
    canvas.drawLine(Offset(9, centerY - 9), Offset(9, centerY + 8), paint);
    canvas.drawLine(Offset(15, centerY - 6), Offset(15, centerY + 8), paint);
    canvas.drawLine(Offset(20, centerY - 8), Offset(22, centerY + 7), paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _LibraryNavPainter oldDelegate) =>
      oldDelegate.color != color;
}
