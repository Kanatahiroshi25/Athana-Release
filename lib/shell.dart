import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_state.dart';
import 'changelog.dart';
import 'design.dart';
import 'nav_bar.dart';
import 'native.dart';
import 'screens/home_screen.dart';
import 'screens/library_screen.dart';
import 'screens/now_playing_screen.dart';
import 'screens/settings_screen.dart';
import 'updates.dart';
import 'widgets.dart';
import 'fa.dart';

/// Main app shell: 3-tab bottom bar (Home, Library, Playing) with Settings accessible from the top-right Library header.
class Shell extends StatefulWidget {
  final AppState state;
  const Shell({super.key, required this.state});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  AppState get state => widget.state;
  double _miniH = 0; // height of the mini player, so Library and Settings can scroll past it

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final sp = state.sp;
      if (sp == null || !mounted) return;
      final seen = sp.getString('athana_seen');
      if (seen != kVersion) {
        sp.setString('athana_seen', kVersion);
        if (seen == null) {
          showWelcome(context, state);
        } else {
          showWhatsNew(context, state, first: true);
        }
        maybeAskSupport(context, state, ask: false);
      } else {
        if (DateTime.now().millisecondsSinceEpoch - state.prefs.lastUpdateCheck > 20 * 3600 * 1000) {
          await checkForUpdate(context, state);
        }
        if (mounted) maybeAskSupport(context, state);
      }
    });
  }

  KeyEventResult _key(FocusNode node, KeyEvent e) {
    if (e is KeyUpEvent || !state.prefs.kbd) return KeyEventResult.ignored;
    if (FocusManager.instance.primaryFocus?.context?.widget is EditableText) return KeyEventResult.ignored;
    final kb = HardwareKeyboard.instance;
    if (kb.isControlPressed || kb.isAltPressed || kb.isMetaPressed) return KeyEventResult.ignored;
    final k = e.logicalKey;
    final first = e is KeyDownEvent;
    if (k == LogicalKeyboardKey.arrowLeft) {
      state.skip(-state.prefs.skipSec);
    } else if (k == LogicalKeyboardKey.arrowRight) {
      state.skip(state.prefs.skipSec);
    } else if (k == LogicalKeyboardKey.arrowUp) {
      Native.volume(1);
    } else if (k == LogicalKeyboardKey.arrowDown) {
      Native.volume(-1);
    } else if (!first) {
      return KeyEventResult.ignored;
    } else if (k == LogicalKeyboardKey.space) {
      state.togglePlay();
    } else if (k == LogicalKeyboardKey.keyN) {
      state.next();
    } else if (k == LogicalKeyboardKey.keyP) {
      state.prev();
    } else if (k == LogicalKeyboardKey.keyM) {
      Native.volume(0);
    } else if (k == LogicalKeyboardKey.keyS) {
      state.toggleShuffle();
    } else if (k == LogicalKeyboardKey.keyR) {
      state.cycleRepeat();
    } else if (k == LogicalKeyboardKey.keyF) {
      state.prefs.focus = !state.prefs.focus;
      state.savePrefs();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      autofocus: true,
      onKeyEvent: _key,
      child: _tabs(context),
    );
  }

  Widget _tabs(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (BuildContext context, Widget? _) {
        final accent = accentOf(state);
        final mq = MediaQuery.of(context);
        final land = mq.orientation == Orientation.landscape && mq.size.width >= 560;
        return ValueListenableBuilder<int>(
          valueListenable: kTab,
          builder: (BuildContext context, int rawTab, Widget? w) {
            // Map legacy tab 2 (Queue/MiniPlayer tap) to 1 (NowPlayingScreen)
            final tab = rawTab == 2 ? 1 : rawTab;
            return PopScope(
              canPop: false,
              onPopInvokedWithResult: (bool didPop, Object? result) {
                if (didPop) return;
                if (tab != 0) {
                  kTab.value = 0;
                } else {
                  Native.moveToBack();
                }
              },
              // The wallpaper sits behind everything, nav bar included, so there is no dark strip under the bar.
              child: Backdrop(
                accent: accent,
                child: Scaffold(
                  backgroundColor: Colors.transparent,
                  extendBody: true,
                  body: Builder(
                    builder: (BuildContext bc) {
                      final hasNav = !(land || (state.prefs.focus && tab == 1));
                      // With extendBody the body runs behind the bottom bar, so screens
                      // must be told the *full* height of everything floating at the
                      // bottom: nav bar + system inset + mini player.
                      // BUG FIX (UI/UX audit): this used to be only the system inset
                      // (MediaQuery.padding.bottom, ~0-24 px), so the ~74 px nav bar
                      // was never reserved and it covered the end of every list —
                      // e.g. "Recently Added & Tracks" in the Library screenshot.
                      final systemBottom = MediaQuery.of(bc).padding.bottom;
                      final navBarH = hasNav ? kOrbitNavBarHeight + systemBottom : 0.0;
                      final miniBottom = hasNav ? navBarH : systemBottom;
                      final showMini = tab != 1 && tab != 5;
                      // GAP FIX: in portrait the mini player is *docked* in the
                      // bottomNavigationBar column, directly above the nav bar
                      // (see below), instead of being positioned in the body by
                      // manual height math. The old calculation stacked the nav
                      // height + system inset on top of a nav bar that already
                      // handles the inset itself, so the mini player floated
                      // far above the bar with a big empty gap between them.
                      // Docked, the total gap is 8 dp (6 inside the mini
                      // player's own padding + a 2 dp spacer in that column).
                      // (The ArchiveTune full-width nav bar was reverted on
                      // 2026-11-30: the user wants their own nav bar design.)
                      final dockMini = showMini && hasNav;
                      // Every tab runs underneath the see-through bar (and the mini player), so there is no dead strip.
                      // The screens are told how much room the bar takes through MediaQuery padding.
                      final under = hasNav;
                      final overlayH = navBarH + (showMini ? _miniH + (dockMini ? 2.0 : 0.0) : 0.0);
                      final padB = under ? 0.0 : overlayH;
                      final mqB = under ? overlayH : 0.0;
                      final mq0 = MediaQuery.of(bc);
                      return Material(
                        color: Colors.transparent,
                        child: SafeArea(
                          bottom: land,
                          child: MediaQuery.removePadding(
                            context: bc,
                            removeBottom: hasNav,
                            child: Row(
                              children: [
                                if (land && !(state.prefs.focus && tab == 1))
                                  _NavRail(
                                    index: tab,
                                    accent: accent,
                                    onTap: (int i) {
                                      tapFeedback(state);
                                      kTab.value = i;
                                    },
                                  ),
                                Expanded(
                                  child: Stack(
                                    children: [
                                      Positioned.fill(
                                        child: Padding(
                                          padding: EdgeInsets.only(bottom: padB),
                                          child: MediaQuery(
                                            data: under ? mq0.copyWith(padding: mq0.padding.copyWith(bottom: mqB)) : mq0,
                                            child: IndexedStack(
                                              index: tab,
                                              children: [
                                                LibraryScreen(state: state), // 0: Library
                                                NowPlayingScreen(state: state), // 1: Playing
                                                NowPlayingScreen(state: state), // 2: Fallback to Playing
                                                SettingsScreen(state: state), // 3: Settings (opened from Library top-right gear)
                                                const SizedBox.shrink(), // 4: Unused
                                                HomeScreen(accent: accent), // 5: Home (YouTube Music)
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                      // Only the non-docked case (landscape, where
                                      // there is a side rail instead of a bottom bar)
                                      // still floats the mini player in the body.
                                      if (showMini && !dockMini)
                                        Positioned(
                                          left: 0,
                                          right: 0,
                                          bottom: miniBottom,
                                          child: _Measure(
                                            onHeight: (double h) {
                                              if ((h - _miniH).abs() > 0.5 && mounted) setState(() => _miniH = h);
                                            },
                                            child: MiniPlayer(state: state, docked: true),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                  bottomNavigationBar: (land || (state.prefs.focus && tab == 1))
                      ? null
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // Mini player docked directly above the nav bar:
                            // one column, one fixed small gap, no height guessing.
                            if (tab != 1 && tab != 5 && state.current != null) ...[
                              _Measure(
                                onHeight: (double h) {
                                  if ((h - _miniH).abs() > 0.5 && mounted) setState(() => _miniH = h);
                                },
                                // The docked MiniPlayer sizes itself to the
                                // nav bar width (see widgets.dart).
                                child: MiniPlayer(state: state, docked: true),
                              ),
                              // Total gap above the nav pill is 8 dp: the
                              // mini player's own 6 dp bottom padding + 2 here.
                              const SizedBox(height: 2),
                            ],
                            _NavBar(
                              index: tab,
                              accent: accent,
                              playing: state.playing,
                              onTap: (int i) {
                                tapFeedback(state);
                                kTab.value = i;
                              },
                            ),
                          ],
                        ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

/// Side navigation rail for landscape orientation (Home, Library, Playing + top-level Settings icon at bottom).
class _NavRail extends StatelessWidget {
  final int index;
  final Color accent;
  final ValueChanged<int> onTap;
  const _NavRail({required this.index, required this.accent, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final l = lighter(accent);
    return Container(
      width: 72,
      decoration: BoxDecoration(
        color: const Color(0xF2090810),
        border: Border(right: BorderSide(color: Colors.white.withAlpha(15))),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          children: [
            for (final i in _NavBar._order)
              Expanded(
                child: InkWell(
                  onTap: () => onTap(i),
                  child: Center(
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      width: 52,
                      padding: const EdgeInsets.symmetric(vertical: 7),
                      decoration: BoxDecoration(
                        color: i == index ? accent.withAlpha(46) : Colors.transparent,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          FaIcon(
                            i == index ? _NavBar._iconsOn[i] : _NavBar._icons[i],
                            size: 23,
                            color: i == index ? l : Colors.white.withAlpha(140),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _NavBar._labels[i],
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                              color: i == index ? l : Colors.white.withAlpha(140),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 3-tab bottom bar (Home, Library, Playing). The look lives in nav_bar.dart; the icons and order live here.
class _NavBar extends StatelessWidget {
  final int index;
  final Color accent;
  final bool playing;
  final ValueChanged<int> onTap;
  const _NavBar({required this.index, required this.accent, required this.playing, required this.onTap});

  static const List<FaIconData> _icons = [
    Fa.grid_view_outlined, // 0 Library
    Fa.headphones_outlined, // 1 Playing
    Fa.queue_music_rounded, // 2 Queue
    Fa.settings_outlined, // 3 Settings
    Fa.smart_display_outlined, // 4 YouTube
    Fa.home_outlined, // 5 Home
  ];
  static const List<FaIconData> _iconsOn = [
    Fa.grid_view_rounded,
    Fa.headphones_rounded,
    Fa.queue_music_rounded,
    Fa.settings_rounded,
    Fa.smart_display_rounded,
    Fa.home_rounded,
  ];
  static const List<String> _labels = ['Library', 'Playing', 'Queue', 'Settings', 'YouTube', 'Home'];

  /// Strictly 3 bottom tabs: Home (5), Library (0), Playing (1). Settings lives in the top-right Library header.
  static const List<int> _order = [5, 0, 1];

  @override
  Widget build(BuildContext context) {
    return OrbitNavBar(
      items: [for (final i in _order) NavItem(_icons[i], _iconsOn[i], _labels[i], i)],
      index: index,
      accent: accent,
      playing: playing,
      playingTab: 1,
      onTap: onTap,
    );
  }
}

/// Tells its parent how tall the child is once it has been laid out.
class _Measure extends StatefulWidget {
  final ValueChanged<double> onHeight;
  final Widget child;
  const _Measure({required this.onHeight, required this.child});

  @override
  State<_Measure> createState() => _MeasureState();
}

class _MeasureState extends State<_Measure> {
  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final box = context.findRenderObject();
      if (box is RenderBox && box.hasSize) widget.onHeight(box.size.height);
    });
    return widget.child;
  }
}
