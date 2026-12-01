import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_state.dart';
import 'design.dart';
import 'edit_dialog.dart';
import 'models.dart';
import 'fa.dart';
import 'nav_bar.dart' show OrbitNavBar, NavItem;
import 'screens/now_playing_screen.dart' show HiResLogo;

Color accentOf(AppState s) => Color(kAccents[s.prefs.accent]);

/// Which of the main tabs is open.
final ValueNotifier<int> kTab = ValueNotifier<int>(0);

void tapFeedback(AppState s) {
  if (s.prefs.haptic) HapticFeedback.selectionClick();
}

void toast(BuildContext context, String text) {
  if (text.isEmpty) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text), behavior: SnackBarBehavior.floating));
}

/// Scrolling single-line text (user request, 2026-11-30): when the text fits
/// its box it behaves exactly like a normal [Text]. When it is too long —
/// long song titles, long artist/CV lists — instead of being cut off with
/// "…" it slowly scrolls sideways so the whole text can be read, pauses at
/// the end, jumps back and repeats. In Performance mode or with
/// "Reduce animations" on it does not scroll and falls back to an ellipsis.
class MarqueeText extends StatefulWidget {
  final String text;
  final TextStyle? style;

  /// Scroll speed in logical pixels per second.
  /// 8 (was 26, then 13 — user feedback both times: "too fast").
  final double velocity;

  /// Only the selected / playing track scrolls (user request, 2026-11-30).
  /// When false the text is frozen: shown from the start, with an ellipsis
  /// if it does not fit — no animation at all.
  final bool active;
  const MarqueeText(this.text, {super.key, this.style, this.velocity = 8, this.active = true});

  @override
  State<MarqueeText> createState() => _MarqueeTextState();
}

class _MarqueeTextState extends State<MarqueeText> {
  final ScrollController _sc = ScrollController();
  bool _looping = false;

  @override
  void didUpdateWidget(MarqueeText old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text && _sc.hasClients) _sc.jumpTo(0);
  }

  @override
  void dispose() {
    _sc.dispose();
    super.dispose();
  }

  Future<void> _runLoop() async {
    if (_looping) return;
    _looping = true;
    // Let the first frame lay out so maxScrollExtent is real.
    await Future<void>.delayed(const Duration(milliseconds: 350));
    while (mounted && _sc.hasClients) {
      if (kLook.value.calm || kLook.value.lite) break;
      final max = _sc.position.maxScrollExtent;
      if (max <= 0) break;
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      if (!mounted || !_sc.hasClients) break;
      final ms = (max / widget.velocity * 1000).round().clamp(400, 90000);
      try {
        await _sc.animateTo(max, duration: Duration(milliseconds: ms), curve: Curves.linear);
      } catch (_) {
        break; // controller was disposed mid-animation
      }
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      if (!mounted || !_sc.hasClients) break;
      _sc.jumpTo(0);
    }
    _looping = false;
  }

  @override
  Widget build(BuildContext context) {
    final style = widget.style ?? DefaultTextStyle.of(context).style;
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) {
        if (!box.hasBoundedWidth) {
          return Text(widget.text, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis, style: style);
        }
        final painter = TextPainter(
          text: TextSpan(text: widget.text, style: style),
          maxLines: 1,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();
        if (painter.width <= box.maxWidth + 1) {
          return Text(widget.text, maxLines: 1, softWrap: false, style: style);
        }
        if (!widget.active || kLook.value.calm || kLook.value.lite) {
          return Text(widget.text, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis, style: style);
        }
        WidgetsBinding.instance.addPostFrameCallback((_) => _runLoop());
        return ClipRect(
          child: SizedBox(
            height: painter.height,
            child: SingleChildScrollView(
              controller: _sc,
              scrollDirection: Axis.horizontal,
              physics: const NeverScrollableScrollPhysics(),
              child: Text(widget.text, maxLines: 1, softWrap: false, style: style),
            ),
          ),
        );
      },
    );
  }
}

File? coverFile(String? path) {
  if (path == null || path.isEmpty) return null;
  final f = File(path);
  return f.existsSync() ? f : null;
}

class Cover extends StatelessWidget {
  final String? path;
  final double size;
  final double? height;
  final double radius;
  const Cover({super.key, this.path, required this.size, this.height, this.radius = 12});

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.of(context).devicePixelRatio;
    final finiteSize = size.isFinite ? size : 300.0;
    final rawH = height ?? finiteSize;
    final h = rawH.isFinite ? rawH : finiteSize;
    final f = coverFile(path);
    Widget child;
    if (f != null) {
      child = Image.file(
        f,
        width: finiteSize,
        height: h,
        fit: BoxFit.cover,
        cacheWidth: finiteSize > 0 ? (finiteSize * dpr).round().clamp(1, 4096).toInt() : null,
        gaplessPlayback: true,
        errorBuilder: (BuildContext c, Object e, StackTrace? st) => _placeholder(finiteSize, h),
      );
    } else {
      child = _placeholder(finiteSize, h);
    }
    return ClipRRect(borderRadius: BorderRadius.circular(radius), child: SizedBox(width: finiteSize, height: h, child: child));
  }

  Widget _placeholder(double w, double h) {
    return Container(
      color: Colors.white.withAlpha(20),
      alignment: Alignment.center,
      child: FaIcon(Fa.music_note_rounded, size: (w < h ? w : h) * 0.42, color: Colors.white.withAlpha(90)),
    );
  }
}

class SpinCover extends StatefulWidget {
  final String? path;
  final double size;
  final bool playing;
  const SpinCover({super.key, this.path, required this.size, required this.playing});

  @override
  State<SpinCover> createState() => _SpinCoverState();
}

class _SpinCoverState extends State<SpinCover> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 9));

  @override
  void initState() {
    super.initState();
    if (widget.playing && !kLook.value.calm) _c.repeat();
  }

  @override
  void didUpdateWidget(SpinCover old) {
    super.didUpdateWidget(old);
    if (widget.playing && !kLook.value.calm && !_c.isAnimating) {
      _c.repeat();
    } else if (!widget.playing && _c.isAnimating) {
      _c.stop();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: [BoxShadow(color: Colors.black.withAlpha(100), blurRadius: 16, offset: const Offset(0, 6))]),
      child: RotationTransition(turns: _c, child: Cover(path: widget.path, size: widget.size, radius: widget.size / 2)),
    );
  }
}

String trackMeta(Track t) {
  final ext = t.ext == 'wave' ? 'wav' : t.ext;
  return <String>[
    if (t.durationMs > 0) fmtTime(t.durationMs),
    if (ext.isNotEmpty) ext,
    if (t.rate > 0) '${(t.rate / 1000).toStringAsFixed(t.rate % 1000 == 0 ? 0 : 1)} kHz',
    if (t.bits > 0) '${t.bits} bit',
  ].join(' | ');
}

class MetaLine extends StatelessWidget {
  final Track track;
  final Color? color;
  const MetaLine({super.key, required this.track, this.color});

  @override
  Widget build(BuildContext context) {
    final txt = trackMeta(track);
    if (txt.isEmpty) return const SizedBox.shrink();
    final c = color ?? Colors.white.withAlpha(110);
    return Row(
      children: [
        FaIcon(Fa.music_note_rounded, size: 11, color: c),
        const SizedBox(width: 4),
        Expanded(child: Text(txt, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: c))),
      ],
    );
  }
}

/// A song counts as Hi-Res when it is a lossless file of more than CD quality (24 bit, or above 48 kHz).
bool isHiResTrack(Track t) => const {'wav', 'wave', 'aif', 'aiff', 'flac'}.contains(t.ext) && (t.bits >= 24 || t.rate > 48000);

class TrackRow extends StatelessWidget {
  final AppState state;
  final Track track;
  final bool active;
  final VoidCallback onTap;
  final Widget? trailing;
  const TrackRow({super.key, required this.state, required this.track, required this.active, required this.onTap, this.trailing});

  @override
  Widget build(BuildContext context) {
    final p = state.prefs;
    final accent = accentOf(state);
    final radius = BorderRadius.circular(16);
    final sub = track.artistLine;
    final meta = p.showMeta && !p.compact;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
      child: Material(
        color: Colors.transparent,
        child: Ink(
          decoration: BoxDecoration(
            color: active ? Colors.white.withAlpha(20) : null,
            borderRadius: radius,
            border: active ? Border.all(color: lighter(accent).withAlpha(60)) : null,
          ),
          child: InkWell(
            borderRadius: radius,
            onTap: onTap,
            child: Padding(
              padding: EdgeInsets.fromLTRB(12, p.compact ? 6 : 9, 4, p.compact ? 6 : 9),
              child: Row(
                children: [
                  Cover(path: track.art, size: p.compact ? 38 : (meta ? 52 : 46), radius: 12),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Long titles/artists scroll (marquee) instead of truncating —
                        // but only on the currently selected/playing row.
                        MarqueeText(track.title, active: active, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: active ? lighter(accent) : Colors.white)),
                        if (!p.compact) MarqueeText(sub, active: active, style: TextStyle(fontSize: 12, color: Colors.white.withAlpha(kTextSecondaryAlpha))),
                        if (meta) MetaLine(track: track),
                      ],
                    ),
                  ),
                  if (track.durationMs > 0 && !meta)
                    Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: Text(fmtTime(track.durationMs), style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white.withAlpha(kTextTertiaryAlpha))),
                    ),
                  if (isHiResTrack(track))
                    Padding(
                      padding: const EdgeInsets.only(left: 6, right: 2),
                      child: HiResLogo(width: p.compact ? 28 : 34),
                    ),
                  trailing ??
                      IconButton(
                        tooltip: 'Add to queue or playlist',
                        // No VisualDensity.compact: keep the default 48dp touch
                        // target (audit: compact shrank it below the minimum).
                        icon: FaIcon(Fa.add_rounded, size: 20, color: Colors.white.withAlpha(180)),
                        onPressed: () {
                          tapFeedback(state);
                          showAddMenu(context, state, track);
                        },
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

Future<String?> askName(BuildContext context, String title, [String initial = '']) async {
  final c = TextEditingController(text: initial);
  final r = await showDialog<String>(
    context: context,
    builder: (BuildContext d) => AlertDialog(
      title: Text(title),
      content: TextField(controller: c, autofocus: true, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(hintText: 'Name')),
      actions: [
        TextButton(onPressed: () => Navigator.of(d).pop(), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.of(d).pop(c.text), child: const Text('Save')),
      ],
    ),
  );
  return r;
}

void showAddMenu(BuildContext context, AppState state, Track t) {
  showModalBottomSheet<void>(
    context: context,
    builder: (BuildContext c) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const FaIcon(Fa.queue_music_rounded),
            title: const Text('Add to queue', style: TextStyle(fontWeight: FontWeight.w600)),
            onTap: () async {
              Navigator.of(c).pop();
              toast(context, await state.addToQueue(t));
            },
          ),
          ListTile(
            leading: const FaIcon(Fa.playlist_add_rounded),
            title: const Text('Add to playlist', style: TextStyle(fontWeight: FontWeight.w600)),
            onTap: () {
              Navigator.of(c).pop();
              showPlaylistPicker(context, state, t);
            },
          ),
          ListTile(
            leading: const FaIcon(Fa.edit_outlined),
            title: const Text('Edit title / artist', style: TextStyle(fontWeight: FontWeight.w600)),
            onTap: () {
              Navigator.of(c).pop();
              showEditDialog(context, state, track: t);
            },
          ),
        ],
      ),
    ),
  );
}

void showPlaylistPicker(BuildContext context, AppState state, Track t) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (BuildContext c) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * 0.6),
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              leading: const FaIcon(Fa.add_rounded),
              title: const Text('New playlist', style: TextStyle(fontWeight: FontWeight.w600)),
              onTap: () async {
                Navigator.of(c).pop();
                final n = await askName(context, 'New playlist');
                if (n == null) return;
                final p = state.createPlaylist(n);
                if (context.mounted) toast(context, state.addToPlaylist(p, t));
              },
            ),
            for (final p in state.playlists)
              ListTile(
                leading: const FaIcon(Fa.format_list_bulleted_rounded),
                title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text('${p.items.length} songs'),
                onTap: () {
                  Navigator.of(c).pop();
                  toast(context, state.addToPlaylist(p, t));
                },
              ),
          ],
        ),
      ),
    ),
  );
}

class SectionLabel extends StatelessWidget {
  final String text;
  const SectionLabel(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 22, 20, 8),
    child: Text(text.toUpperCase(), style: TextStyle(fontSize: 11, letterSpacing: 3.2, fontWeight: FontWeight.w700, color: Colors.white.withAlpha(kTextTertiaryAlpha))),
  );
}

/// Small floating mini-player card: round cover, title/artist, and prev / play-pause / next.
///
/// Two appearances (user feedback, 2026-11-30): the default is the ORIGINAL
/// design — a compact 290 dp pill — used everywhere (TrackList, GroupList,
/// Playlists, landscape shell). Only the mini player docked above the nav
/// bar in the main shell passes [docked] and gets the newer wide, tinted
/// look the user approved for the Library. Restyling this shared widget
/// without the split had leaked the new look into every other screen.
class MiniPlayer extends StatelessWidget {
  final AppState state;
  final bool docked;
  const MiniPlayer({super.key, required this.state, this.docked = false});

  static Widget _circle({
    required FaIconData icon,
    required double box,
    required double iconSize,
    required Color bg,
    required Color fg,
    required VoidCallback onTap,
  }) {
    return Material(
      color: bg,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(width: box, height: box, child: FaIcon(icon, size: iconSize, color: fg)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (BuildContext context, Widget? _) {
        final t = state.current;
        if (t == null) return const SizedBox.shrink();
        final accent = accentOf(state);
        final l = lighter(accent);
        final ext = t.ext.isEmpty ? 'FLAC' : t.ext.toUpperCase();
        final sub = t.artist.isNotEmpty ? t.artist : t.name;
        final tonal = Colors.white.withAlpha(16);
        final fg = Colors.white.withAlpha(225);

        return Padding(
          // Docked: the mini player sizes ITSELF to the nav bar width —
          // 24 dp side margins (same breathing room as the pill) and a
          // 400 dp cap, mirroring navPillWidthFor in nav_bar.dart. The 6 dp
          // bottom padding is part of the gap above the nav bar.
          padding: docked ? const EdgeInsets.fromLTRB(24, 0, 24, 6) : const EdgeInsets.fromLTRB(12, 0, 12, 6),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: docked ? 400 : 290),
              child: Container(
            decoration: BoxDecoration(
              // Docked: tinted with the accent (ArchiveTune-like, approved for
              // the Library). Default: the original solid colour.
              color: docked ? Color.lerp(const Color(0xFF191922), accent, 0.32) : const Color(0xFF1A1A23),
              borderRadius: BorderRadius.circular(docked ? 20 : 22),
              border: Border.all(color: Colors.white.withAlpha(14)),
              boxShadow: [
                BoxShadow(color: Colors.black.withAlpha(100), blurRadius: 10, offset: const Offset(0, 4)),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              children: [
                Positioned(
                  left: -30,
                  top: -30,
                  bottom: -30,
                  width: 130,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: Alignment.centerLeft,
                          radius: 1.0,
                          colors: [accent.withAlpha(34), Colors.transparent],
                        ),
                      ),
                    ),
                  ),
                ),
                Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: () {
                      Navigator.of(context).popUntil((Route<dynamic> r) => r.isFirst);
                      kTab.value = 2; // Opens the Playing tab
                    },
                    child: Padding(
                      padding: docked ? const EdgeInsets.fromLTRB(12, 10, 12, 10) : const EdgeInsets.fromLTRB(9, 7, 8, 7),
                      child: Row(
                        children: [
                          Cover(path: t.art, size: docked ? 48 : 40, radius: docked ? 24 : 20),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                MarqueeText(
                                  t.title,
                                  // Scrolls only while actually playing; paused = frozen.
                                  active: state.playing,
                                  style: const TextStyle(fontSize: 13, height: 1.2, fontWeight: FontWeight.w700, letterSpacing: -0.1),
                                ),
                                Row(
                                  children: [
                                    Flexible(
                                      child: MarqueeText(
                                        sub,
                                        active: state.playing,
                                        style: TextStyle(fontSize: 11, height: 1.2, color: Colors.white.withAlpha(kTextSecondaryAlpha)),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      ext,
                                      style: TextStyle(fontSize: 8, height: 1.2, fontWeight: FontWeight.w800, color: l.withAlpha(200)),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 4),
                          _circle(
                            icon: Fa.fast_rewind_rounded,
                            box: 36,
                            iconSize: 19,
                            bg: tonal,
                            fg: fg,
                            onTap: () {
                              tapFeedback(state);
                              state.prev();
                            },
                          ),
                          const SizedBox(width: 3),
                          _circle(
                            icon: state.playing ? Fa.pause_rounded : Fa.play_arrow_rounded,
                            box: docked ? 48 : 44,
                            iconSize: 26,
                            bg: docked ? Colors.white : l, // docked: big white button; original: accent
                            fg: const Color(0xFF0B0B10),
                            onTap: () {
                              tapFeedback(state);
                              state.togglePlay();
                            },
                          ),
                          const SizedBox(width: 3),
                          _circle(
                            icon: Fa.fast_forward_rounded,
                            box: 36,
                            iconSize: 19,
                            bg: tonal,
                            fg: fg,
                            onTap: () {
                              tapFeedback(state);
                              state.next();
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                // Hairline progress, drawn over the bottom edge so it adds no height.
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: 2,
                  child: IgnorePointer(
                    child: RepaintBoundary(
                      child: ValueListenableBuilder<int>(
                        valueListenable: state.positionMs,
                        builder: (BuildContext c, int pos, Widget? w) {
                          final f = state.durationMs > 0 ? (pos / state.durationMs).clamp(0.0, 1.0).toDouble() : 0.0;
                          return Stack(
                            children: [
                              Positioned.fill(child: ColoredBox(color: Colors.white.withAlpha(12))),
                              Positioned.fill(
                                child: FractionallySizedBox(
                                  alignment: Alignment.centerLeft,
                                  widthFactor: f,
                                  child: ColoredBox(color: l),
                                ),
                              ),
                            ],
                          );
                        },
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
    );
  }
}

Future<void> addFromDrive(BuildContext context, AppState state, {bool sync = false}) async {
  if (!state.driveHintSeen) {
    final go = await showDialog<bool>(
      context: context,
      builder: (BuildContext c) => AlertDialog(
        title: const Text('Add music from Google Drive'),
        content: const Text(
          'On the next screen:\n\n'
              '1. Open your music folder in Drive. If you do not see Drive, tap the menu at the top left and choose it.\n'
              '2. Press and hold one song, then tap Select all.\n'
              '3. Tap Open.\n\n'
              'A song is saved on your phone the first time you play it, so it plays without internet after that. Your phone keeps only the songs you play, within a storage limit you can change in Settings (you can also save everything, or nothing). Next time the picker opens in the same folder. New songs in Drive need this step again; songs you already added are skipped.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(c).pop(true), child: const Text('Continue')),
        ],
      ),
    );
    if (go != true) return;
    state.driveHintSeen = true;
  }
  final msg = await state.addFiles(drive: true, sync: sync);
  if (context.mounted && msg.isNotEmpty) toast(context, msg);
}

bool trackMatches(Track t, String query) {
  final words = query.toLowerCase().split(RegExp(r'\s+')).where((String w) => w.isNotEmpty);
  if (words.isEmpty) return true;
  final hay = '${t.title} ${t.artist} ${t.album} ${t.albumArtist} ${t.name} ${t.genre} ${t.composer}'.toLowerCase();
  return words.every(hay.contains);
}

class SearchBox extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final String info;
  final ValueChanged<String> onChanged;
  const SearchBox({super.key, required this.controller, required this.hint, required this.info, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            decoration: glass(radius: 16),
            child: TextField(
              controller: controller,
              autofocus: true,
              onChanged: onChanged,
              textInputAction: TextInputAction.search,
              style: const TextStyle(fontSize: 16),
              decoration: InputDecoration(
                hintText: hint,
                hintStyle: TextStyle(color: Colors.white.withAlpha(100)),
                prefixIcon: FaIcon(Fa.search_rounded, color: Colors.white.withAlpha(140)),
                suffixIcon: controller.text.isEmpty
                    ? null
                    : IconButton(
                  icon: const FaIcon(Fa.close_rounded),
                  onPressed: () {
                    controller.clear();
                    onChanged('');
                  },
                ),
                border: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 14),
              ),
            ),
          ),
          if (info.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 0, 0),
              child: Text(info, style: TextStyle(color: Colors.white.withAlpha(112), fontSize: 12, fontWeight: FontWeight.w600)),
            ),
        ],
      ),
    );
  }
}
/// The nav bar for pushed Library sub-pages (All Songs, Albums, Playlists,
/// Queue, …). Those routes cover the shell, so its bottom bar disappears —
/// the user asked for the nav bar to stay visible there too (2026-11-30).
/// Same pill, same three tabs; the active tab is Library, and tapping any
/// tab pops back to the shell and switches to it.
class SubNavBar extends StatelessWidget {
  final AppState state;
  const SubNavBar({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    return OrbitNavBar(
      items: const [
        NavItem(Fa.home_outlined, Fa.home_rounded, 'Home', 5),
        NavItem(Fa.grid_view_outlined, Fa.grid_view_rounded, 'Library', 0),
        NavItem(Fa.headphones_outlined, Fa.headphones_rounded, 'Playing', 1),
      ],
      index: 0,
      accent: accentOf(state),
      playing: state.playing,
      playingTab: 1,
      onTap: (int i) {
        tapFeedback(state);
        Navigator.of(context).popUntil((Route<dynamic> r) => r.isFirst);
        kTab.value = i;
      },
    );
  }
}
