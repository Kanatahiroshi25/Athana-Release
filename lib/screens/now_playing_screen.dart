import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_svg/flutter_svg.dart';

import '../app_state.dart';
import '../design.dart';
import '../edit_dialog.dart';
import '../hires.dart';
import '../models.dart';
import '../widgets.dart';
import 'analysis_screen.dart';
import 'eq_screen.dart';
import 'lyrics_view.dart';
import 'queue_screen.dart';
import 'signal_path.dart';
import '../fa.dart';

class NowPlayingScreen extends StatefulWidget {
  final AppState state;
  const NowPlayingScreen({super.key, required this.state});
  @override
  State<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends State<NowPlayingScreen> {
  String _peakKey = '';
  List<double> _peaks = const <double>[];
  int _viewMode = 0; // 0 = Cover Art, 1 = Synced Lyrics, 2 = File & ID3 Info
  int _rtab = 0;

  AppState get s => widget.state;

  List<double> _peaksFor(Track t) {
    if (_peakKey != t.key) {
      _peakKey = t.key;
      _peaks = pseudoPeaks(t.title);
    }
    return _peaks;
  }

  void _closePlayer(BuildContext context) {
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else {
      kTab.value = 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: s,
      builder: (BuildContext context, Widget? _) {
        final t = s.current;
        final accent = accentOf(s);

        if (t == null) {
          return Scaffold(
            backgroundColor: Colors.transparent,
            body: SafeArea(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 84,
                      height: 84,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: const Color(0xFF12121A),
                        border: Border.all(color: Colors.white.withAlpha(20)),
                      ),
                      child: FaIcon(Fa.headphones_rounded, size: 40, color: Colors.white.withAlpha(80)),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Nothing playing yet',
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: Colors.white),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Pick any song from Your Library to start listening.',
                      style: TextStyle(fontSize: 13, color: Colors.white.withAlpha(130)),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        if (_isLand) {
          return Stack(children: [
            _landscape(context, t, accent),
            if (s.prefs.focus)
              Positioned(
                top: 8,
                right: 12,
                child: SafeArea(child: _RoundBtn(icon: Fa.fullscreen_exit_rounded, tooltip: 'Leave focus mode', onTap: () { s.prefs.focus = false; s.savePrefs(); })),
              ),
          ]);
        }

        final art = coverFile(t.art);

        return Scaffold(
          backgroundColor: Colors.transparent, // the app's wallpaper / glow shows through, also under the bottom bar
          body: Stack(
            fit: StackFit.expand,
            children: [
              // 1. Dynamic Blurred Artwork or Ambient Mesh Backdrop
              if (art != null && !kLook.value.lite && kLook.value.wall == null && kLook.value.bg != 'minimal')
                Positioned.fill(
                  child: RepaintBoundary(
                    child: Opacity(
                      opacity: 0.42,
                      child: ImageFiltered(
                        imageFilter: ui.ImageFilter.blur(sigmaX: 65, sigmaY: 65),
                        child: Image(image: ResizeImage(FileImage(art), width: 120), fit: BoxFit.cover),
                      ),
                    ),
                  ),
                )
              else
                Positioned(
                  top: -80,
                  left: -60,
                  right: -60,
                  height: 420,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: const Alignment(0, -0.3),
                          radius: 0.95,
                          colors: [
                            accent.withAlpha(70),
                            accent.withAlpha(18),
                            Colors.transparent,
                          ],
                          stops: const [0.0, 0.55, 1.0],
                        ),
                      ),
                    ),
                  ),
                ),

              // 2. Obsidian Readability Vignette
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        const Color(0xFF08080C).withAlpha(90),
                        const Color(0xFF08080C).withAlpha(165),
                        const Color(0xFF08080C).withAlpha(165),
                        const Color(0xFF08080C).withAlpha(0), // clear at the very bottom, so no dark band under the bar
                      ],
                      stops: const [0.0, 0.55, 0.80, 1.0],
                    ),
                  ),
                ),
              ),

              // 2b. Galaxy field (stars, nebula, shooting stars)
              if (!kLook.value.lite)
                Positioned.fill(child: IgnorePointer(child: _GalaxyField(state: s, accent: accent))),

              // 3. Align Orbital player layout
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Column(
                    children: [
                      const SizedBox(height: 6),
                      if (s.prefs.focus)
                        Align(
                          alignment: Alignment.centerRight,
                          child: _RoundBtn(icon: Fa.fullscreen_exit_rounded, tooltip: 'Leave focus mode', onTap: () { s.prefs.focus = false; s.savePrefs(); }),
                        )
                      else ...[
                        _orbitTop(context, t, accent),
                        const SizedBox(height: 10),
                        _orbitTabs(accent),
                      ],
                      const SizedBox(height: 8),

                      // Centre stage: orbit deck / synced lyrics / file and ID3 lab
                      Expanded(
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 320),
                          switchInCurve: Curves.easeOutCubic,
                          switchOutCurve: Curves.easeInCubic,
                          layoutBuilder: (Widget? current, List<Widget> previous) => Stack(
                            clipBehavior: Clip.none,
                            alignment: Alignment.center,
                            children: <Widget>[...previous, if (current != null) current],
                          ),
                          child: _viewMode == 1
                              ? Container(
                            key: const ValueKey<String>('lyrics_view'),
                            decoration: BoxDecoration(
                              color: const Color(0xFF12121A).withAlpha(215),
                              borderRadius: BorderRadius.circular(26),
                              border: Border.all(color: Colors.white.withAlpha(22)),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: LyricsView(state: s, accent: accent),
                          )
                              : _viewMode == 2
                              ? _fileInfoCard(t, accent)
                              : (kLook.value.lite
                              ? _coverArt(t, accent)
                              : _OrbitDeck(key: const ValueKey<String>('orbit_view'), state: s, track: t, accent: accent, peaks: _peaksFor(t))),
                        ),
                      ),

                      const SizedBox(height: 8),
                      if (!s.prefs.focus) _orbitTrackInfo(t, accent),

                      // Loading from Google Drive, or the reason a song could not play
                      if (s.prepping) Padding(padding: const EdgeInsets.only(top: 6), child: Text('Getting this song from Google Drive…', style: TextStyle(fontSize: 12, color: Colors.white.withAlpha(170)))),
                      if (s.error != null) Padding(padding: const EdgeInsets.fromLTRB(12, 6, 12, 0), child: Text(s.error!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: Color(0xFFFF8A80)))),

                      const SizedBox(height: 10),

                      // The orbit ring is the main progress bar. The other tabs get the merged deck:
                      // the waveform with the play buttons sitting on it.
                      const SizedBox(height: 4),
                      if (_viewMode != 0 || kLook.value.lite)
                        _WaveDeck(state: s, peaks: _peaksFor(t), accent: accent, height: 150, overlay: _mergedControls(accent))
                      else
                        _controls(accent),

                      if (!s.prefs.focus) ...[
                        const SizedBox(height: 6),
                        _nextCard(accent),
                      ],
                      const SizedBox(height: 10),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // ---------------------------------------------------------------- Top Bar
  Widget _topBar(BuildContext context, Color accent) {
    return Row(
      children: [
        _RoundBtn(
          icon: Fa.keyboard_arrow_down_rounded,
          tooltip: 'Back to Library',
          onTap: () => _closePlayer(context),
        ),
        Expanded(
          child: Column(
            children: [
              Text(
                'PLAYING FROM LIBRARY',
                style: TextStyle(
                  fontSize: 9.5,
                  letterSpacing: 2.2,
                  fontWeight: FontWeight.w800,
                  color: Colors.white.withAlpha(120),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                s.outLabel.isEmpty ? 'Athana Audio Engine' : s.outLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: lighter(accent),
                ),
              ),
            ],
          ),
        ),
        _RoundBtn(
          icon: Fa.equalizer_rounded,
          tooltip: 'Equalizer & DSP',
          active: s.prefs.eqOn,
          accent: accent,
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (BuildContext _) => EqScreen(state: s)),
          ),
        ),
        const SizedBox(width: 8),
        _RoundBtn(
          icon: Fa.more_horiz_rounded,
          tooltip: 'More options',
          onTap: () => _moreSheet(accent),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------- Cover Art (Safe Finite Sizing)
  Widget _coverArt(Track t, Color accent) {
    final bits = s.hrState == 'done' && s.hrResult != null ? ((s.hrResult!['bits'] ?? 0) as int) : t.bits;
    final rate = s.infoRate > 0 ? s.infoRate : t.rate;
    final isHiRes = const {'wav', 'wave', 'aif', 'aiff', 'flac'}.contains(t.ext) && (bits >= 24 || rate > 48000);
    final hasArt = coverFile(t.art) != null;

    return Center(
      key: const ValueKey<String>('cover_view'),
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints box) {
          final side = math.min(box.maxWidth, box.maxHeight).clamp(120.0, 340.0).toDouble();
          return Container(
            width: side,
            height: side,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(28),
              color: const Color(0xFF12121A),
              border: Border.all(color: Colors.white.withAlpha(22)),
              boxShadow: [
                BoxShadow(
                  color: accent.withAlpha(70),
                  blurRadius: 42,
                  offset: const Offset(0, 18),
                  spreadRadius: -10,
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (hasArt)
                  Cover(path: t.art, size: side, height: side, radius: 0)
                else
                  Container(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: const Alignment(-0.2, -0.25),
                        radius: 0.95,
                        colors: [
                          accent.withAlpha(95),
                          const Color(0xFF161624),
                          const Color(0xFF0D0D14),
                        ],
                        stops: const [0.0, 0.58, 1.0],
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Container(
                      width: side * 0.36,
                      height: side * 0.36,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: const Color(0xFF08080C).withAlpha(190),
                        border: Border.all(color: Colors.white.withAlpha(35), width: 1.5),
                      ),
                      child: FaIcon(
                        Fa.music_note_rounded,
                        size: side * 0.17,
                        color: lighter(accent),
                      ),
                    ),
                  ),
                if (isHiRes)
                  const Positioned(
                    top: 14,
                    right: 14,
                    child: HiResLogo(width: 42),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  // ---------------------------------------------------------------- File & ID3 Technical Card (Tab 2)
  Widget _fileInfoCard(Track t, Color accent) {
    final bits = s.hrState == 'done' && s.hrResult != null ? ((s.hrResult!['bits'] ?? 0) as int) : t.bits;
    final rate = s.infoRate > 0 ? s.infoRate : t.rate;
    final codec = t.ext.isEmpty ? 'AUDIO' : t.ext.toUpperCase();
    final cover = coverFile(t.art);
    final String artSource = t.editArt.isNotEmpty
        ? 'Picked by you'
        : (cover == null
            ? 'None found'
            : ((t.folderArt.isNotEmpty && t.baseArt == t.folderArt) ? 'Folder picture' : 'Inside the file'));
    final int kbps = (t.size > 0 && t.durationMs > 0) ? ((t.size * 8) / t.durationMs).round() : 0;
    String mb(int b) => b >= 1048576 ? '${(b / 1048576).toStringAsFixed(2)} MB' : '${(b / 1024).toStringAsFixed(0)} KB';
    String day(int ms) {
      final d = DateTime.fromMillisecondsSinceEpoch(ms);
      String two(int n) => n.toString().padLeft(2, '0');
      return '${d.year}-${two(d.month)}-${two(d.day)}';
    }

    String edited(String shown, String base, String edit) => edit.isNotEmpty && edit != base ? '$shown  (edited)' : shown;

    final sections = <(String, List<(String, String)>)>[
      (
        'Tags',
        <(String, String)>[
          ('Title', edited(t.title, t.baseTitle, t.editTitle)),
          ('Artist', t.artist.isEmpty ? 'Unknown artist' : edited(t.artist, t.baseArtist, t.editArtist)),
          ('Album', t.album.isEmpty ? 'Unknown album' : edited(t.album, t.baseAlbum, t.editAlbum)),
          ('Album Artist', t.albumArtist.isEmpty ? '—' : t.albumArtist),
          ('Composer', t.composer.isEmpty ? '—' : t.composer),
          ('Genre', t.genre.isEmpty ? '—' : t.genre),
          ('Year', t.year.isEmpty ? '—' : edited(t.year, t.baseYear, t.editYear)),
          ('Tags read', t.metaDone ? 'Yes' : 'Not yet'),
        ],
      ),
      (
        'Audio',
        <(String, String)>[
          ('Format', codec),
          ('Bit depth', bits > 0 ? '$bits-bit' : 'Unknown'),
          ('Sample rate', rate > 0 ? '${(rate / 1000).toStringAsFixed(rate % 1000 == 0 ? 0 : 1)} kHz' : 'Unknown'),
          ('Average bitrate', kbps > 0 ? '≈ $kbps kbps' : 'Unknown'),
          ('Length', t.durationMs > 0 ? fmtTime(t.durationMs) : 'Unknown'),
        ],
      ),
      (
        'File',
        <(String, String)>[
          ('File name', t.name),
          ('Size', t.size > 0 ? mb(t.size) : 'Unknown'),
          ('Folder', t.folder.isEmpty ? 'Local storage' : t.folder),
          ('Where', t.cloud ? 'Cloud (fetched when played)' : 'On this phone'),
          ('Modified', t.modified > 0 ? day(t.modified) : 'Unknown'),
        ],
      ),
      (
        'Library',
        <(String, String)>[
          ('Play count', '${t.plays} plays'),
          ('Last played', t.lastPlayed > 0 ? day(t.lastPlayed) : 'Never'),
        ],
      ),
    ];

    Widget header(String text) => Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 6),
          child: Text(
            text.toUpperCase(),
            style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 1.2, color: lighter(accent).withAlpha(220)),
          ),
        );

    Widget row(String k, String v) => Padding(
          padding: const EdgeInsets.only(bottom: 7),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 104,
                child: Text(k, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Colors.white.withAlpha(125))),
              ),
              Expanded(
                child: Text(v, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white)),
              ),
            ],
          ),
        );

    return Container(
      key: const ValueKey<String>('info_view'),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      decoration: BoxDecoration(
        color: const Color(0xFF12121A).withAlpha(230),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white.withAlpha(22)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  FaIcon(Fa.memory_rounded, size: 17, color: lighter(accent)),
                  const SizedBox(width: 8),
                  const Text('ID3 & Lab', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800)),
                ],
              ),
              TextButton.icon(
                style: TextButton.styleFrom(visualDensity: VisualDensity.compact, foregroundColor: lighter(accent)),
                onPressed: () => showEditDialog(context, s, track: t),
                icon: const FaIcon(Fa.edit_outlined, size: 14),
                label: const Text('Edit Tags', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
          const Divider(height: 8, color: Colors.white12),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                // Cover information
                header('Cover'),
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: SizedBox(
                          width: 64,
                          height: 64,
                          child: cover == null
                              ? ColoredBox(color: Colors.white.withAlpha(14), child: FaIcon(Fa.music_note_rounded, size: 22, color: Colors.white.withAlpha(90)))
                              : Image(image: ResizeImage(FileImage(cover), width: 160), fit: BoxFit.cover),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _CoverFacts(file: cover, source: artSource, sizeText: cover == null ? '' : mb(cover.lengthSync())),
                      ),
                    ],
                  ),
                ),
                for (final sec in sections) ...[
                  header(sec.$1),
                  for (final r in sec.$2) row(r.$1, r.$2),
                ],
                const SizedBox(height: 6),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------- Track Info Row
  Widget _trackInfoRow(Track t, Color accent) {
    final artist = t.artist.trim().isEmpty ? 'Unknown artist' : t.artist.trim();
    final album = t.album.trim();
    final sub = album.isEmpty ? artist : '$artist • $album';

    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Marquee: the Now Playing title/artist scroll when too long.
              MarqueeText(
                t.title,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.5,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 3),
              MarqueeText(
                sub,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: Colors.white.withAlpha(178),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        _RoundBtn(
          icon: Fa.playlist_add_rounded,
          tooltip: 'Add to playlist or queue',
          size: 38,
          onTap: () {
            tapFeedback(s);
            showAddMenu(context, s, t);
          },
        ),
      ],
    );
  }

  // ---------------------------------------------------------------- Quality & DSP Badges
  Widget _buildQualityIndicator(Track t, Color accent) {
    final bits = s.hrState == 'done' && s.hrResult != null ? ((s.hrResult!['bits'] ?? 0) as int) : t.bits;
    final fileRate = s.infoRate > 0 ? s.infoRate : t.rate;
    final ext = t.ext.isEmpty ? 'FLAC' : t.ext.toUpperCase();
    final isHiRes = const {'wav', 'wave', 'aif', 'aiff', 'flac'}.contains(t.ext) && (bits >= 24 || fileRate > 48000);

    final parts = <String>[
      ext,
      if (bits > 0) '$bits-bit',
      if (fileRate > 0) '${(fileRate / 1000).toStringAsFixed(fileRate % 1000 == 0 ? 0 : 1)} kHz',
    ];

    return Row(
      children: [
        GestureDetector(
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (BuildContext _) => AnalysisScreen(state: s)),
          ),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
            decoration: BoxDecoration(
              color: const Color(0xFF141420),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: accent.withAlpha(90)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                FaIcon(Fa.graphic_eq_rounded, size: 13, color: lighter(accent)),
                const SizedBox(width: 6),
                Text(
                  parts.join(' · '),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.3,
                    color: lighter(accent),
                  ),
                ),
                if (isHiRes) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFC857),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: const Text(
                      'HI-RES',
                      style: TextStyle(fontSize: 8.5, fontWeight: FontWeight.w900, color: Color(0xFF08080C)),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        GestureDetector(
          onTap: () => showSignalPath(context, s),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: const Color(0xFF12121A),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.white.withAlpha(20)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                FaIcon(
                  s.infoBp ? Fa.verified_rounded : Fa.route_rounded,
                  size: 12.5,
                  color: s.infoBp ? const Color(0xFF34D399) : Colors.white.withAlpha(150),
                ),
                const SizedBox(width: 5),
                Text(
                  s.infoBp ? 'Bit-Perfect' : 'Signal Path',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: s.infoBp ? const Color(0xFF34D399) : Colors.white.withAlpha(170),
                  ),
                ),
              ],
            ),
          ),
        ),
        const Spacer(),
        // A-B Loop quick button
        GestureDetector(
          onTap: () {
            tapFeedback(s);
            toast(context, s.loopStep());
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            decoration: BoxDecoration(
              color: s.loopA >= 0 ? accent.withAlpha(35) : const Color(0xFF12121A),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: s.loopA >= 0 ? accent : Colors.white.withAlpha(20),
              ),
            ),
            child: Text(
              s.loopB >= 0 ? 'A–B ON' : (s.loopA >= 0 ? 'A SET' : 'A–B'),
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                color: s.loopA >= 0 ? lighter(accent) : Colors.white.withAlpha(140),
              ),
            ),
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------- Transport Controls
  Widget _controls(Color accent) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        IconButton(
          tooltip: 'Shuffle',
          icon: FaIcon(
            Fa.shuffle_rounded,
            size: 22,
            color: s.shuffle ? lighter(accent) : Colors.white.withAlpha(110),
          ),
          onPressed: () {
            tapFeedback(s);
            s.toggleShuffle();
          },
        ),
        IconButton(
          iconSize: 38,
          icon: const FaIcon(Fa.skip_previous_rounded, color: Colors.white),
          onPressed: () {
            tapFeedback(s);
            s.prev();
          },
        ),
        GestureDetector(
          onTap: () {
            tapFeedback(s);
            s.togglePlay();
          },
          child: Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [lighter(accent), accent],
              ),
              boxShadow: [
                BoxShadow(
                  color: accent.withAlpha(110),
                  blurRadius: 28,
                  offset: const Offset(0, 8),
                  spreadRadius: -4,
                ),
              ],
            ),
            child: FaIcon(
              s.playing ? Fa.pause_rounded : Fa.play_arrow_rounded,
              size: 40,
              color: const Color(0xFF08080C),
            ),
          ),
        ),
        IconButton(
          iconSize: 38,
          icon: const FaIcon(Fa.skip_next_rounded, color: Colors.white),
          onPressed: () {
            tapFeedback(s);
            s.next();
          },
        ),
        IconButton(
          tooltip: 'Repeat',
          icon: FaIcon(
            s.repeat == 2 ? Fa.repeat_one_rounded : Fa.repeat_rounded,
            size: 22,
            color: s.repeat > 0 ? lighter(accent) : Colors.white.withAlpha(110),
          ),
          onPressed: () {
            tapFeedback(s);
            s.cycleRepeat();
          },
        ),
      ],
    );
  }

  /// Buttons for the merged deck: shuffle and repeat in the top corners, the transport in the middle.
  Widget _mergedControls(Color accent) {
    final dim = Colors.white.withAlpha(150);
    return Stack(
      children: [
        Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _DeckCirc(size: 38, icon: Fa.skip_previous_rounded, iconSize: 16, dim: true, tooltip: 'Previous', onTap: () { tapFeedback(s); s.prev(); }),
              const SizedBox(width: 8),
              _DeckCirc(size: 52, icon: Fa.replay_10_rounded, iconSize: 24, tooltip: 'Back 10 s', onTap: () => s.seekTo(math.max(0, s.positionMs.value - 10000))),
              const SizedBox(width: 8),
              _DeckCirc(
                size: 78,
                icon: s.playing ? Fa.pause_rounded : Fa.play_arrow_rounded,
                iconSize: 38,
                ring: lighter(accent),
                glow: accent,
                tooltip: s.playing ? 'Pause' : 'Play',
                onTap: () { tapFeedback(s); s.togglePlay(); },
              ),
              const SizedBox(width: 8),
              _DeckCirc(
                size: 52,
                icon: Fa.forward_10_rounded,
                iconSize: 24,
                tooltip: 'Forward 10 s',
                onTap: () {
                  final end = s.durationMs > 0 ? s.durationMs : (1 << 30);
                  s.seekTo(math.min(end, s.positionMs.value + 10000));
                },
              ),
              const SizedBox(width: 8),
              _DeckCirc(size: 38, icon: Fa.skip_next_rounded, iconSize: 16, dim: true, tooltip: 'Next', onTap: () { tapFeedback(s); s.next(); }),
            ],
          ),
        ),
        Positioned(
          left: 0,
          top: 0,
          child: _DeckCirc(
            size: 32,
            icon: Fa.shuffle_rounded,
            iconSize: 14,
            dim: !s.shuffle,
            ring: s.shuffle ? lighter(accent) : null,
            tooltip: 'Shuffle',
            onTap: () { tapFeedback(s); s.toggleShuffle(); },
          ),
        ),
        Positioned(
          right: 0,
          top: 0,
          child: _DeckCirc(
            size: 32,
            icon: s.repeat == 2 ? Fa.repeat_one_rounded : Fa.repeat_rounded,
            iconSize: 14,
            dim: s.repeat == 0,
            ring: s.repeat > 0 ? lighter(accent) : null,
            tooltip: 'Repeat',
            onTap: () { tapFeedback(s); s.cycleRepeat(); },
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------- Bottom 3-Tab Switcher + Up Next Queue Dock
  Widget _bottomDrawerDock(Track currentTrack, Color accent) {
    final next = (s.index + 1 < s.queue.length)
        ? s.queue[s.index + 1]
        : (s.queue.isNotEmpty ? s.queue.first : null);

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFF12121A),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withAlpha(20)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Segmented 3-Tab Pill Switcher (Cover / Synced Lyrics / File & ID3 + Queue)
          Row(
            children: [
              Expanded(
                child: _ModeTabBtn(
                  label: 'Cover',
                  icon: Fa.album_rounded,
                  active: _viewMode == 0,
                  accent: accent,
                  onTap: () => setState(() => _viewMode = 0),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _ModeTabBtn(
                  label: 'Lyrics',
                  icon: Fa.lyrics_rounded,
                  active: _viewMode == 1,
                  accent: accent,
                  onTap: () => setState(() => _viewMode = 1),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _ModeTabBtn(
                  label: 'File & ID3',
                  icon: Fa.info_outline_rounded,
                  active: _viewMode == 2,
                  accent: accent,
                  onTap: () => setState(() => _viewMode = 2),
                ),
              ),
            ],
          ),
          if (next != null) ...[
            const SizedBox(height: 8),
            Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: _queueSheet,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: const Color(0xFF171722),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Colors.white.withAlpha(14)),
                  ),
                  child: Row(
                    children: [
                      _CoverSmall(track: next),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'UP NEXT  ·  ${s.index + 1}/${s.queue.length}',
                              style: TextStyle(
                                fontSize: 9.5,
                                letterSpacing: 1.4,
                                fontWeight: FontWeight.w800,
                                color: lighter(accent),
                              ),
                            ),
                            const SizedBox(height: 1.5),
                            Text(
                              next.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Colors.white),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.white.withAlpha(16),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            FaIcon(Fa.queue_music_rounded, size: 15, color: Colors.white.withAlpha(190)),
                            const SizedBox(width: 4),
                            Text(
                              'Queue',
                              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white.withAlpha(200)),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ---------------------------------------------------------------- Align Orbital pieces
  Widget _orbitTop(BuildContext context, Track t, Color accent) {
    return SizedBox(
      height: 40,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Center(
            child: Text(
              'NOW PLAYING',
              style: TextStyle(fontSize: 10, letterSpacing: 2.4, fontWeight: FontWeight.w800, color: Colors.white.withAlpha(120)),
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: _RoundBtn(icon: Fa.keyboard_arrow_down_rounded, tooltip: 'Back to Library', onTap: () => _closePlayer(context)),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _RoundBtn(
                  icon: Fa.equalizer_rounded,
                  tooltip: 'Equalizer & DSP',
                  active: s.prefs.eqOn,
                  accent: accent,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (BuildContext _) => EqScreen(state: s)),
                  ),
                ),
                const SizedBox(width: 8),
                _RoundBtn(icon: Fa.more_horiz_rounded, tooltip: 'More options', onTap: () => _moreSheet(accent)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _orbitTabs(Color accent) {
    Widget tab(String label, bool active, VoidCallback onTap) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          decoration: BoxDecoration(
            color: active ? accent.withAlpha(52) : Colors.transparent,
            borderRadius: BorderRadius.circular(99),
          ),
          child: Text(
            label,
            style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: active ? lighter(accent) : Colors.white.withAlpha(140)),
          ),
        ),
      );
    }

    return Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Container(
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            color: const Color(0xFF12121A).withAlpha(190),
            borderRadius: BorderRadius.circular(99),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              tab('Orbital', _viewMode == 0, () => setState(() => _viewMode = 0)),
              tab('Lyrics', _viewMode == 1, () => setState(() => _viewMode = 1)),
              tab('ID3 & Lab', _viewMode == 2, () => setState(() => _viewMode = 2)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _orbitTrackInfo(Track t, Color accent) {
    final artist = t.artist.trim().isEmpty ? 'Unknown artist' : t.artist.trim();
    final album = t.album.trim();
    final sub = album.isEmpty ? artist : '$artist • $album';
    final loopOn = s.loopA >= 0;

    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                t.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, letterSpacing: -0.5, color: Colors.white),
              ),
              const SizedBox(height: 3),
              Text(
                sub,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: Colors.white.withAlpha(155)),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        GestureDetector(
          onTap: () {
            tapFeedback(s);
            toast(context, s.loopStep());
          },
          child: Container(
            height: 38,
            padding: const EdgeInsets.symmetric(horizontal: 11),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: loopOn ? accent.withAlpha(40) : const Color(0xFF14141F),
              borderRadius: BorderRadius.circular(99),
              border: Border.all(color: loopOn ? accent : Colors.white.withAlpha(22)),
            ),
            child: Text(
              s.loopB >= 0 ? 'A–B ON' : (s.loopA >= 0 ? 'A SET' : 'A–B'),
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: loopOn ? lighter(accent) : Colors.white.withAlpha(170)),
            ),
          ),
        ),
        const SizedBox(width: 8),
        _RoundBtn(
          icon: Fa.playlist_add_rounded,
          tooltip: 'Add to playlist or queue',
          size: 38,
          onTap: () {
            tapFeedback(s);
            showAddMenu(context, s, t);
          },
        ),
      ],
    );
  }

  Widget _nextCard(Color accent) {
    if (s.queue.length < 2) return const SizedBox.shrink();
    final ni = s.index + 1 < s.queue.length ? s.index + 1 : 0;
    final next = s.queue[ni];
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: _queueSheet,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: const Color(0xFF12121A).withAlpha(215),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Colors.white.withAlpha(18)),
          ),
          child: Row(
            children: [
              _CoverSmall(track: next),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'NEXT • ${ni + 1}/${s.queue.length}',
                      style: TextStyle(fontSize: 9.5, letterSpacing: 1.4, fontWeight: FontWeight.w800, color: lighter(accent)),
                    ),
                    const SizedBox(height: 1.5),
                    Text(
                      next.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Colors.white),
                    ),
                  ],
                ),
              ),
              FaIcon(Fa.chevron_up, size: 15, color: Colors.white.withAlpha(170)),
              const SizedBox(width: 6),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- Sheets
  void _queueSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: kSheet,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (BuildContext c) => SizedBox(
        height: MediaQuery.of(c).size.height * 0.82,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(color: Colors.white.withAlpha(64), borderRadius: BorderRadius.circular(2)),
              ),
            ),
            Expanded(child: QueueScreen(state: s)),
          ],
        ),
      ),
    );
  }

  void _moreSheet(Color accent) {
    final t = s.current;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: kSheet,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (BuildContext c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2))),
            const SizedBox(height: 12),
            ListTile(
              leading: const FaIcon(Fa.equalizer_rounded),
              title: const Text('Equalizer & Mixer'),
              subtitle: Text(s.prefs.eqOn ? 'Active · ${s.prefs.eqPreset}' : 'Off'),
              onTap: () {
                Navigator.pop(c);
                Navigator.push(context, MaterialPageRoute<void>(builder: (_) => EqScreen(state: s)));
              },
            ),
            ListTile(
              leading: const FaIcon(Fa.graphic_eq_rounded),
              title: const Text('Signal Path & Bit-Perfect Info'),
              onTap: () {
                Navigator.pop(c);
                showSignalPath(context, s);
              },
            ),
            ListTile(
              leading: const FaIcon(Fa.analytics_outlined),
              title: const Text('Audio Spectrum Analysis'),
              onTap: () {
                Navigator.pop(c);
                Navigator.push(context, MaterialPageRoute<void>(builder: (_) => AnalysisScreen(state: s)));
              },
            ),
            if (t != null)
              ListTile(
                leading: const FaIcon(Fa.edit_outlined),
                title: const Text('Edit Song Tags & Cover'),
                onTap: () {
                  Navigator.pop(c);
                  showEditDialog(context, s, track: t);
                },
              ),
            ListTile(
              leading: const FaIcon(Fa.speed_rounded),
              title: const Text('Playback Speed'),
              subtitle: Text('${s.speed}×'),
              onTap: () {
                Navigator.pop(c);
                _speedSheet(accent);
              },
            ),
            ListTile(
              leading: const FaIcon(Fa.timer_rounded),
              title: const Text('Sleep Timer'),
              subtitle: Text(s.stopAfter ? 'End of song' : (s.sleepMinutes > 0 ? '${s.sleepMinutes} min' : 'Off')),
              onTap: () {
                Navigator.pop(c);
                _sleepSheet(accent);
              },
            ),
          ],
        ),
      ),
    );
  }

  void _speedSheet(Color accent) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: kSheet,
      builder: (BuildContext c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Playback speed', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final r in const [0.5, 0.75, 1.0, 1.25, 1.5, 2.0])
                    PillChoice(
                      label: '$r×',
                      selected: s.speed == r,
                      accent: accent,
                      onTap: () {
                        s.setSpeed(r);
                        Navigator.of(c).pop();
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _sleepSheet(Color accent) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: kSheet,
      builder: (BuildContext c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Sleep timer', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final m in const [0, 15, 30, 45, 60, 90])
                    PillChoice(
                      label: m == 0 ? 'Off' : '$m min',
                      selected: s.sleepMinutes == m && !s.stopAfter,
                      accent: accent,
                      onTap: () {
                        s.setSleep(m);
                        Navigator.of(c).pop();
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- Landscape Mode
  bool get _isLand {
    final mq = MediaQuery.of(context);
    return mq.orientation == Orientation.landscape && mq.size.width >= 560;
  }

  Widget _landscape(BuildContext context, Track t, Color accent) {
    final art = coverFile(t.art);
    return Scaffold(
      backgroundColor: const Color(0xFF08080C),
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (art != null && !kLook.value.lite && kLook.value.wall == null && kLook.value.bg != 'minimal')
            Positioned.fill(
              child: RepaintBoundary(
                child: Opacity(
                  opacity: 0.45,
                  child: ImageFiltered(
                    imageFilter: ui.ImageFilter.blur(sigmaX: 60, sigmaY: 60),
                    child: Image(image: ResizeImage(FileImage(art), width: 120), fit: BoxFit.cover),
                  ),
                ),
              ),
            ),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.black.withAlpha(80), Colors.black.withAlpha(220)],
                ),
              ),
            ),
          ),
          if (!kLook.value.lite)
            Positioned.fill(child: IgnorePointer(child: _GalaxyField(state: s, accent: accent))),
          SafeArea(
            child: Row(
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 350),
                      child: _rtab == 1
                          ? Container(
                        key: const ValueKey<String>('land_lyrics'),
                        decoration: glass(radius: 28),
                        clipBehavior: Clip.antiAlias,
                        child: LyricsView(state: s, accent: accent),
                      )
                          : (kLook.value.lite
                          ? _coverArt(t, accent)
                          : _OrbitDeck(key: const ValueKey<String>('land_orbit'), state: s, track: t, accent: accent, peaks: _peaksFor(t))),
                    ),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(0, 18, 28, 18),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _topBar(context, accent),
                        const Spacer(),
                        _trackInfoRow(t, accent),
                        if (s.prepping) Padding(padding: const EdgeInsets.only(top: 6), child: Text('Getting this song from Google Drive\u2026', style: TextStyle(fontSize: 12, color: Colors.white.withAlpha(170)))),
                        if (s.error != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(s.error!, style: const TextStyle(fontSize: 12, color: Color(0xFFFF8A80)))),
                        const SizedBox(height: 14),
                        _buildQualityIndicator(t, accent),
                        const SizedBox(height: 18),
                        if (_rtab != 0 || kLook.value.lite) _WaveDeck(state: s, peaks: _peaksFor(t), accent: accent, height: 70),
                        const SizedBox(height: 14),
                        _controls(accent),
                        const Spacer(),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            _StripTab(label: 'Cover', active: _rtab == 0, accent: accent, onTap: () => setState(() => _rtab = 0)),
                            const SizedBox(width: 28),
                            _StripTab(label: 'Lyrics', active: _rtab == 1, accent: accent, onTap: () => setState(() => _rtab = 1)),
                            const SizedBox(width: 28),
                            _StripTab(label: 'Queue (${s.queue.length})', active: false, accent: accent, onTap: _queueSheet),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ Helper Widgets

class _ModeTabBtn extends StatelessWidget {
  final String label;
  final FaIconData icon;
  final bool active;
  final Color accent;
  final VoidCallback onTap;

  const _ModeTabBtn({
    required this.label,
    required this.icon,
    required this.active,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 7),
        decoration: BoxDecoration(
          color: active ? accent.withAlpha(36) : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: active ? accent.withAlpha(130) : Colors.transparent,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            FaIcon(
              icon,
              size: 14,
              color: active ? lighter(accent) : Colors.white.withAlpha(130),
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                color: active ? Colors.white : Colors.white.withAlpha(140),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StripTab extends StatelessWidget {
  final String label;
  final bool active;
  final Color accent;
  final VoidCallback onTap;
  const _StripTab({required this.label, required this.active, required this.accent, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: IntrinsicWidth(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: active ? Colors.white : Colors.white.withAlpha(110),),
              ),
              const SizedBox(height: 4),
              Container(
                height: 2,
                decoration: BoxDecoration(
                  color: active ? accent : Colors.transparent,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoundBtn extends StatelessWidget {
  final FaIconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool active;
  final Color? accent;
  final double size;

  const _RoundBtn({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.active = false,
    this.accent,
    this.size = 40,
  });

  @override
  Widget build(BuildContext context) {
    final c = accent ?? const Color(0xFF9D8DF1);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        shape: const CircleBorder(),
        child: Ink(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: active ? c.withAlpha(38) : const Color(0xFF14141F),
            border: Border.all(
              color: active ? c.withAlpha(140) : Colors.white.withAlpha(22),
            ),
          ),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(
              width: size,
              height: size,
              child: FaIcon(
                icon,
                size: size * 0.48,
                color: active ? lighter(c) : Colors.white.withAlpha(210),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Fixed _CoverSmall using Track.art instead of non-existent track.thumbnail.
class _CoverSmall extends StatelessWidget {
  final Track track;
  const _CoverSmall({required this.track});

  @override
  Widget build(BuildContext context) {
    return Cover(path: track.art, size: 38, radius: 9);
  }
}

class AudioQualityIndicator extends StatelessWidget {
  final String format;
  final int fileRate;
  final int directRate;
  final int bits;
  final int kbps;
  final String label;
  final bool isHiRes;
  final String scanState;
  final Color accentColor;

  const AudioQualityIndicator({
    super.key,
    required this.format,
    required this.fileRate,
    required this.directRate,
    required this.bits,
    required this.kbps,
    required this.label,
    required this.isHiRes,
    required this.scanState,
    required this.accentColor,
  });

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

class HiResLogo extends StatelessWidget {
  final double width;
  const HiResLogo({super.key, this.width = 44});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: SvgPicture.asset(
        'assets/icons/hires_audio.svg',
        width: width,
        height: width,
        semanticsLabel: 'Hi-Res Audio',
      ),
    );
  }
}

// ------------------------------------------------------------------ WaveDeck (Seekbar)

class _WaveDeck extends StatefulWidget {
  final AppState state;
  final List<double> peaks;
  final Color accent;
  final double height;
  final Widget? overlay; // drawn over the bars, e.g. the play buttons (the "merged" deck)
  const _WaveDeck({required this.state, required this.peaks, required this.accent, this.height = 68, this.overlay});
  @override
  State<_WaveDeck> createState() => _WaveDeckState();
}

class _WaveDeckState extends State<_WaveDeck> with SingleTickerProviderStateMixin {
  static const double _loop = 6.981317;
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(microseconds: 6981317));
  double? drag;
  AppState get s => widget.state;

  @override
  void initState() {
    super.initState();
    s.addListener(_sync);
    _sync();
  }

  void _sync() {
    if (s.playing && !_c.isAnimating) {
      _c.repeat();
    } else if (!s.playing && _c.isAnimating) {
      _c.stop();
    }
  }

  @override
  void dispose() {
    s.removeListener(_sync);
    _c.dispose();
    super.dispose();
  }

  double _frac(Offset p, double w) => (p.dx / w).clamp(0.0, 1.0).toDouble();

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: s.positionMs,
      builder: (BuildContext context, int pos, Widget? _) {
        final dur = s.durationMs;
        final prog = (drag ?? (dur > 0 ? pos / dur : 0.0)).clamp(0.0, 1.0).toDouble();
        final shown = (prog * dur).round();

        return SizedBox(
          height: widget.height,
          child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints box) {
              final w = box.maxWidth;
              return Stack(
                children: [
                  Positioned.fill(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapUp: dur > 0 ? (TapUpDetails d) => s.seekTo((_frac(d.localPosition, w) * dur).round()) : null,
                      onHorizontalDragStart: dur > 0 ? (DragStartDetails d) => setState(() => drag = _frac(d.localPosition, w)) : null,
                      onHorizontalDragUpdate: dur > 0 ? (DragUpdateDetails d) => setState(() => drag = _frac(d.localPosition, w)) : null,
                      onHorizontalDragEnd: (DragEndDetails d) {
                        final f = drag;
                        setState(() => drag = null);
                        if (f != null && dur > 0) s.seekTo((f * dur).round());
                      },
                      onHorizontalDragCancel: () => setState(() => drag = null),
                      child: AnimatedBuilder(
                        animation: _c,
                        builder: (BuildContext context, Widget? _) => CustomPaint(
                          painter: _BarsPainter(
                            widget.peaks,
                            prog,
                            widget.accent,
                            s.playing,
                            _c.value * _loop,
                            loopA: dur > 0 && s.loopA >= 0 ? s.loopA / dur : -1,
                            loopB: dur > 0 && s.loopB >= 0 ? s.loopB / dur : -1,
                            restAlpha: widget.overlay != null ? 120 : 55,
                          ),
                          size: Size.infinite,
                        ),
                      ),
                    ),
                  ),
                  if (widget.overlay != null) Positioned.fill(bottom: 18, child: widget.overlay!),
                  Positioned(
                    left: 0,
                    bottom: 0,
                    child: Text(
                      fmtTime(shown),
                      style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Colors.white.withAlpha(155)),
                    ),
                  ),
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: GestureDetector(
                      onTap: () {
                        s.prefs.remain = !s.prefs.remain;
                        s.savePrefs();
                      },
                      child: Text(
                        s.prefs.remain ? '-${fmtTime(math.max(0, dur - shown))}' : fmtTime(dur),
                        style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: Colors.white.withAlpha(155)),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }
}

class _BarsPainter extends CustomPainter {
  final List<double> peaks;
  final double prog;
  final Color accent;
  final bool playing;
  final double tm;
  final double loopA, loopB;
  final int restAlpha;
  const _BarsPainter(this.peaks, this.prog, this.accent, this.playing, this.tm, {this.loopA = -1, this.loopB = -1, this.restAlpha = 55});

  @override
  void paint(Canvas canvas, Size size) {
    const bw = 3.8, gap = 2.8;
    final w = size.width, h = size.height - 18;
    if (w <= 0 || h <= 0 || peaks.isEmpty) return;

    final n = math.max(1, ((w + gap) / (bw + gap)).floor());
    final played = Paint()..color = accent;
    final glow = Paint()
      ..color = accent.withAlpha(90)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
    final rest = Paint()..color = Colors.white.withAlpha(restAlpha);

    for (var i = 0; i < n; i++) {
      final a = (i / n * peaks.length).floor();
      final b = math.max(a + 1, ((i + 1) / n * peaks.length).floor());
      var v = 0.0;
      for (var k = a; k < b && k < peaks.length; k++) {
        v = math.max(v, peaks[k]);
      }
      v = math.max(0.08, v);

      final dist = ((i + 0.5) - prog * n).abs();
      final bounce = playing && dist < 5 ? 1 + 0.18 * math.sin(tm * 9 - i * 0.7) * (1 - dist / 5) : 1.0;
      final bh = math.min(h, math.max(4.0, v * h * 0.88) * bounce);

      final r = RRect.fromRectAndRadius(Rect.fromLTWH(i * (bw + gap), (h - bh) / 2, bw, bh), const Radius.circular(2));
      final done = (i + 0.5) / n <= prog;

      if (done) {
        canvas.drawRRect(r, glow);
        canvas.drawRRect(r, played);
      } else {
        canvas.drawRRect(r, rest);
      }
    }

    if (loopA >= 0) {
      final ax = loopA.clamp(0.0, 1.0) * w;
      if (loopB > loopA) {
        canvas.drawRect(Rect.fromLTRB(ax, 0, loopB.clamp(0.0, 1.0) * w, h), Paint()..color = accent.withAlpha(30));
      }
      void mark(double x, String t) {
        canvas.drawRect(Rect.fromLTWH(x - 1, 0, 2, h), Paint()..color = Colors.white.withAlpha(200));
        final tp = TextPainter(
          text: TextSpan(text: t, style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: Colors.white)),
          textDirection: TextDirection.ltr,
        )..layout();
        final bx = math.min(w - tp.width - 6, math.max(0.0, x + 2));
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(bx, 0, tp.width + 6, 14), const Radius.circular(4)), Paint()..color = accent.withAlpha(210));
        tp.paint(canvas, Offset(bx + 3, 1.5));
      }
      mark(ax, 'A');
      if (loopB > loopA) mark(loopB.clamp(0.0, 1.0) * w, 'B');
    }

    if (prog > 0) {
      final x = math.min(w - 2, prog * w) - 1;
      canvas.drawRect(Rect.fromLTWH(x, 0, 2, h), Paint()..color = Colors.white);
    }
  }

  @override
  bool shouldRepaint(covariant _BarsPainter old) =>
      old.loopA != loopA ||
          old.loopB != loopB ||
          old.prog != prog ||
          old.accent != accent ||
          old.playing != playing ||
          old.tm != tm ||
          old.restAlpha != restAlpha ||
          !identical(old.peaks, peaks);
}

// ------------------------------------------------------------------ Align Orbital deck

class _OrbitDeck extends StatefulWidget {
  final AppState state;
  final Track track;
  final Color accent;
  final List<double> peaks;
  const _OrbitDeck({super.key, required this.state, required this.track, required this.accent, this.peaks = const <double>[]});
  @override
  State<_OrbitDeck> createState() => _OrbitDeckState();
}

class _OrbitDeckState extends State<_OrbitDeck> with TickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 48));
  late final AnimationController _burst = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));
  double? _drag;
  bool _wasPlaying = false;
  AppState get s => widget.state;

  @override
  void initState() {
    super.initState();
    _burst.value = 1.0;
    _wasPlaying = s.playing;
    s.addListener(_sync);
    _sync();
  }

  @override
  void didUpdateWidget(covariant _OrbitDeck old) {
    super.didUpdateWidget(old);
    if (old.track.key != widget.track.key) _burst.forward(from: 0);
  }

  void _sync() {
    if (s.playing && !_c.isAnimating) {
      _c.repeat();
    } else if (!s.playing && _c.isAnimating) {
      _c.stop();
    }
    if (_wasPlaying != s.playing) {
      _wasPlaying = s.playing;
      if (mounted) setState(() {});
    }
  }

  @override
  void dispose() {
    s.removeListener(_sync);
    _c.dispose();
    _burst.dispose();
    super.dispose();
  }

  bool _onRing(Offset p, double d) => (p - Offset(d / 2, d / 2)).distance > d * 0.345;

  double _fracAt(Offset p, double d) {
    var a = math.atan2(p.dy - d / 2, p.dx - d / 2) + math.pi / 2;
    if (a < 0) a += 2 * math.pi;
    return (a / (2 * math.pi)).clamp(0.0, 1.0).toDouble();
  }

  double _ampAt(double prog) {
    final p = widget.peaks;
    if (p.isEmpty) return 0.6;
    final i = (prog * (p.length - 1)).round().clamp(0, p.length - 1);
    return p[i].clamp(0.0, 1.0).toDouble();
  }

  Widget _chip(String label, String value, Color accent, bool right) {
    return GestureDetector(
      onTap: () => showSignalPath(context, s),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: const Color(0xFF12121A).withAlpha(220),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.white.withAlpha(22)),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 150),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: right ? Alignment.centerRight : Alignment.centerLeft,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: right ? CrossAxisAlignment.end : CrossAxisAlignment.start,
              children: [
                Text(label, style: TextStyle(fontSize: 7.5, letterSpacing: 1.2, fontWeight: FontWeight.w800, color: Colors.white.withAlpha(115))),
                const SizedBox(height: 1),
                Text(value, maxLines: 1, softWrap: false, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: lighter(accent))),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _disc(double dd, Color accent) {
    final t = widget.track;
    final hasArt = coverFile(t.art) != null;
    return Container(
      width: dd,
      height: dd,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0xFF12121A),
        boxShadow: [BoxShadow(color: accent.withAlpha(90), blurRadius: 40, spreadRadius: -6)],
      ),
      child: ClipOval(
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (hasArt)
              Cover(path: t.art, size: dd, height: dd, radius: 0)
            else
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(-0.2, -0.25),
                    radius: 0.95,
                    colors: [accent.withAlpha(110), const Color(0xFF161624), const Color(0xFF0D0D14)],
                    stops: const [0.0, 0.58, 1.0],
                  ),
                ),
                child: Align(
                  alignment: const Alignment(0, -0.78),
                  child: Container(
                    width: 9,
                    height: 9,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: lighter(accent)),
                  ),
                ),
              ),
            const Positioned.fill(child: CustomPaint(painter: _GroovePainter())),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: SweepGradient(
                    colors: [
                      Colors.transparent,
                      Colors.white.withAlpha(34),
                      Colors.transparent,
                      Colors.transparent,
                      Colors.white.withAlpha(26),
                      Colors.transparent,
                    ],
                    stops: const [0.0, 0.07, 0.2, 0.5, 0.57, 0.7],
                  ),
                ),
              ),
            ),
            Center(
              child: Container(
                width: dd * 0.17,
                height: dd * 0.17,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFF08080C),
                  border: Border.all(color: Colors.white.withAlpha(60), width: 1.5),
                ),
                child: Center(
                  child: Container(
                    width: dd * 0.04,
                    height: dd * 0.04,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: accent.withAlpha(200)),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _qualityCard(Color accent) {
    final t = widget.track;
    final bits = s.hrState == 'done' && s.hrResult != null ? ((s.hrResult!['bits'] ?? 0) as int) : t.bits;
    final rate = s.infoRate > 0 ? s.infoRate : t.rate;
    final ext = t.ext.isEmpty ? 'FLAC' : t.ext.toUpperCase();
    final isHiRes = const {'wav', 'wave', 'aif', 'aiff', 'flac'}.contains(t.ext) && (bits >= 24 || rate > 48000);
    final rateTxt = rate > 0 ? '${(rate / 1000).toStringAsFixed(rate % 1000 == 0 ? 0 : 1)} kHz' : '';
    final spec = <String>[if (bits > 0) '$bits-bit', if (rateTxt.isNotEmpty) rateTxt].join(' \u00b7 ');
    return GestureDetector(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (BuildContext _) => AnalysisScreen(state: s)),
      ),
      child: Container(
        padding: const EdgeInsets.fromLTRB(8, 6, 10, 6),
        decoration: BoxDecoration(
          color: const Color(0xFF12121A).withAlpha(225),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: accent.withAlpha(95)),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 190),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isHiRes) const HiResLogo(width: 30) else FaIcon(Fa.graphic_eq_rounded, size: 24, color: lighter(accent)),
                const SizedBox(width: 8),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(ext, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w900, letterSpacing: 0.4, color: lighter(accent))),
                    if (spec.isNotEmpty) Text(spec, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Colors.white.withAlpha(185))),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Queue positions of the next two songs that can be jumped to.
  List<int> _nextIdx() {
    final n = s.queue.length;
    final out = <int>[];
    if (n < 2) return out;
    for (var k = 1; k <= 2; k++) {
      var i = s.index + k;
      if (i >= n) {
        if (s.repeat > 0) {
          i %= n;
        } else {
          break;
        }
      }
      if (i == s.index) break;
      out.add(i);
    }
    return out;
  }

  // Layout of the cluster in units of the big circle's diameter (big circle centred on 0,0).
  static const Offset _u2 = Offset(-0.30, -0.37); // next 2, upper left
  static const Offset _u1 = Offset(-0.32, 0.38); // next 1, lower left
  static const double _ur = 0.20; // radius of a next-song circle

  Widget _bubble(int slot, int idx, double size) {
    final tr = s.queue[idx];
    final accent = widget.accent;
    return AnimatedBuilder(
      animation: _c,
      builder: (BuildContext context, Widget? child) => Transform.translate(
        offset: Offset(0, 3.5 * math.sin(_c.value * 2 * math.pi * (slot == 1 ? 4 : 3) + slot)),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            IgnorePointer(child: CustomPaint(size: Size.square(size), painter: _MiniOrbitPainter(_c.value, accent, false, slot))),
            child!,
            IgnorePointer(child: CustomPaint(size: Size.square(size), painter: _MiniOrbitPainter(_c.value, accent, true, slot))),
          ],
        ),
      ),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 380),
        child: _NextBubble(
          key: ValueKey<String>('nb${slot}_${tr.key}_$idx'),
          track: tr,
          size: size,
          accent: accent,
          label: 'NEXT $slot',
          spin: _c,
          dir: slot == 1 ? 1.0 : -1.0,
          onTap: () {
            tapFeedback(s);
            s.playIndex(idx);
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final accent = widget.accent;
    final outTxt = s.infoBp ? 'Bit-perfect' : (s.outLabel.isEmpty ? 'Engine' : s.outLabel);
    final nexts = _nextIdx();
    final has1 = nexts.isNotEmpty;
    final has2 = nexts.length > 1;

    return LayoutBuilder(
      key: const ValueKey<String>('orbit_layout'),
      builder: (BuildContext context, BoxConstraints box) {
        final w = box.maxWidth, h = box.maxHeight;
        var x0 = -0.5, x1 = 0.5, y0 = -0.5, y1 = 0.5;
        if (has1) {
          x0 = math.min(x0, _u1.dx - _ur);
          y1 = math.max(y1, _u1.dy + _ur);
        }
        if (has2) {
          x0 = math.min(x0, _u2.dx - _ur);
          y0 = math.min(y0, _u2.dy - _ur);
        }
        final d = math.max(80.0, math.min(math.min(w / (x1 - x0), h / (y1 - y0)), 640.0)).toDouble();
        final cx = (w - d * (x1 - x0)) / 2 - d * x0;
        final cy = (h - d * (y1 - y0)) / 2 - d * y0;
        final rs = d * _ur;
        final big = Offset(cx, cy);
        final c1 = big + _u1 * d;
        final c2 = big + _u2 * d;
        final chips = d >= 230;

        return SizedBox(
          width: w,
          height: h,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              // merged glow between the three circles
              Positioned.fill(
                child: IgnorePointer(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _GooPainter(
                        <Offset>[big, if (has1) c1, if (has2) c2],
                        <double>[d / 2, if (has1) rs, if (has2) rs],
                        accent,
                      ),
                    ),
                  ),
                ),
              ),
              if (has2) Positioned(left: c2.dx - rs, top: c2.dy - rs, width: rs * 2, height: rs * 2, child: _bubble(2, nexts[1], rs * 2)),
              if (has1) Positioned(left: c1.dx - rs, top: c1.dy - rs, width: rs * 2, height: rs * 2, child: _bubble(1, nexts[0], rs * 2)),
              // the song that is playing
              Positioned(
                left: cx - d / 2,
                top: cy - d / 2,
                width: d,
                height: d,
                child: _CircleHit(child: _bigDeck(d, accent)),
              ),
              Positioned(right: w - (cx + d / 2), top: cy - d / 2, child: _qualityCard(accent)),
              if (chips) Positioned(right: w - (cx + d / 2), top: cy + d / 2 - 34, child: _chip('OUTPUT', outTxt, accent, true)),
            ],
          ),
        );
      },
    );
  }

  Widget _bigDeck(double d, Color accent) {
    final both = Listenable.merge(<Listenable>[_c, _burst]);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (TapUpDetails u) {
        final dur = s.durationMs;
        if (_onRing(u.localPosition, d)) {
          if (dur > 0) s.seekTo((_fracAt(u.localPosition, d) * dur).round());
        } else {
          tapFeedback(s);
          s.togglePlay();
        }
      },
      onPanStart: (DragStartDetails u) {
        if (s.durationMs > 0 && _onRing(u.localPosition, d)) setState(() => _drag = _fracAt(u.localPosition, d));
      },
      onPanUpdate: (DragUpdateDetails u) {
        if (_drag != null) setState(() => _drag = _fracAt(u.localPosition, d));
      },
      onPanEnd: (DragEndDetails u) {
        final f = _drag;
        setState(() => _drag = null);
        if (f != null && s.durationMs > 0) s.seekTo((f * s.durationMs).round());
      },
      onPanCancel: () => setState(() => _drag = null),
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          // back layer: halo, spiral dust, ticks, progress comet, back half of the orbits
          ValueListenableBuilder<int>(
            valueListenable: s.positionMs,
            builder: (BuildContext context, int pos, Widget? _) {
              final dur = s.durationMs;
              final prog = (_drag ?? (dur > 0 ? pos / dur : 0.0)).clamp(0.0, 1.0).toDouble();
              final amp = _ampAt(prog);
              return RepaintBoundary(
                child: AnimatedBuilder(
                  animation: both,
                  builder: (BuildContext context, Widget? _) => CustomPaint(
                    size: Size.square(d),
                    painter: _OrbitPainter(
                      prog,
                      accent,
                      _c.value,
                      amp,
                      _burst.value,
                      s.playing,
                      false,
                      loopA: dur > 0 && s.loopA >= 0 ? s.loopA / dur : -1,
                      loopB: dur > 0 && s.loopB >= 0 ? s.loopB / dur : -1,
                      peaks: widget.peaks,
                    ),
                  ),
                ),
              );
            },
          ),
          // the record
          AnimatedBuilder(
            animation: both,
            child: _disc(d * 0.66, accent),
            builder: (BuildContext context, Widget? child) {
              final b = Curves.easeOutBack.transform(_burst.value.clamp(0.0, 1.0).toDouble());
              return Transform.scale(
                scale: 0.8 + 0.2 * b,
                child: Transform.rotate(angle: _c.value * 2 * math.pi * 2, child: child),
              );
            },
          ),
          // front layer: front half of the orbits with moons passing over the record
          IgnorePointer(
            child: RepaintBoundary(
              child: AnimatedBuilder(
                animation: _c,
                builder: (BuildContext context, Widget? _) => CustomPaint(
                  size: Size.square(d),
                  painter: _OrbitPainter(0, accent, _c.value, 0, 1, s.playing, true),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Only the round part of the big deck takes touches, so the next-song circles that overlap
/// its square stay tappable.
class _CircleHit extends SingleChildRenderObjectWidget {
  const _CircleHit({required Widget child}) : super(child: child);
  @override
  RenderObject createRenderObject(BuildContext context) => _RenderCircleHit();
}

class _RenderCircleHit extends RenderProxyBox {
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if ((position - size.center(Offset.zero)).distance > size.width / 2) return false;
    return super.hitTest(result, position: position);
  }
}

/// Apple Music style tile for a song without artwork: grey gradient and a soft note.
class _NoArt extends StatelessWidget {
  final double size;
  const _NoArt({required this.size});

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF4B4B52), Color(0xFF25252A)],
        ),
      ),
      child: Center(child: FaIcon(Fa.music_note_rounded, size: size * 0.46, color: const Color(0xFFB4B4BC))),
    );
  }
}

class _NextBubble extends StatelessWidget {
  final Track track;
  final double size;
  final Color accent;
  final String label;
  final VoidCallback onTap;
  final Animation<double> spin;
  final double dir;
  const _NextBubble({super.key, required this.track, required this.size, required this.accent, required this.label, required this.onTap, required this.spin, required this.dir});

  @override
  Widget build(BuildContext context) {
    final hasArt = coverFile(track.art) != null;
    final k = (size / 130).clamp(1.0, 1.9).toDouble();
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: const Color(0xFF25252A),
          border: Border.all(color: Colors.white.withAlpha(70), width: 1.3),
        ),
        child: ClipOval(
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (hasArt)
                AnimatedBuilder(
                  animation: spin,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Cover(path: track.art, size: size, height: size, radius: 0),
                      const Positioned.fill(child: CustomPaint(painter: _GroovePainter())),
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: SweepGradient(
                              colors: [
                                Colors.transparent,
                                Colors.white.withAlpha(34),
                                Colors.transparent,
                                Colors.transparent,
                                Colors.white.withAlpha(26),
                                Colors.transparent,
                              ],
                              stops: const [0.0, 0.07, 0.2, 0.5, 0.57, 0.7],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  builder: (BuildContext context, Widget? child) => Transform.rotate(angle: spin.value * 2 * math.pi * 2 * dir, child: child),
                )
              else
                _NoArt(size: size),
              Center(
                child: Container(
                  width: size * 0.15,
                  height: size * 0.15,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF08080C),
                    border: Border.all(color: Colors.white.withAlpha(60), width: 1.2),
                  ),
                  child: Center(
                    child: Container(
                      width: size * 0.035,
                      height: size * 0.035,
                      decoration: BoxDecoration(shape: BoxShape.circle, color: accent.withAlpha(200)),
                    ),
                  ),
                ),
              ),
              Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: EdgeInsets.only(bottom: size * 0.09),
                  child: Container(
                    constraints: BoxConstraints(maxWidth: size * 0.74),
                    padding: EdgeInsets.symmetric(horizontal: 8 * k, vertical: 3 * k),
                    decoration: BoxDecoration(color: Colors.black.withAlpha(150), borderRadius: BorderRadius.circular(10 * k)),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(label, style: TextStyle(fontSize: 8.5 * k, letterSpacing: 1.3, fontWeight: FontWeight.w900, color: lighter(accent))),
                        Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 10.5 * k, fontWeight: FontWeight.w800, color: Colors.white),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

const List<_Orb> _kMiniOrbs = <_Orb>[
  _Orb(-0.55, 0.30, 1.36, 4, 0.0, 3.2, 0),
  _Orb(0.75, 0.24, 1.28, -6, 2.3, 2.4, 1),
  _Orb(1.7, 0.26, 1.2, -3, 4.1, 3.8, 3),
];

/// Mini version of the main orbiter around a next-song circle: halo, scanner light, tick ring
/// with a travelling wave, spiral dust, stardust, three orbits with trailing moons.
class _MiniOrbitPainter extends CustomPainter {
  final double t; // 0..1 over 48 s
  final Color accent;
  final bool front;
  final int seed;
  const _MiniOrbitPainter(this.t, this.accent, this.front, this.seed);

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    final dir = seed.isEven ? 1.0 : -1.0;
    final beat = math.pow(math.max(0.0, math.sin(t * 48 * 2 * math.pi)), 6).toDouble();

    if (!front) {
      // halo
      canvas.drawCircle(
        c,
        r * 1.75,
        Paint()
          ..shader = RadialGradient(
            colors: [accent.withAlpha(0), accent.withAlpha((44 + 34 * beat).round()), accent.withAlpha(0)],
            stops: const [0.5, 0.66, 1.0],
          ).createShader(Rect.fromCircle(center: c, radius: r * 1.75)),
      );

      // spiral dust
      final dust = <Offset>[];
      for (var i = 0; i < 44; i++) {
        final u = i / 43;
        final h1 = math.sin(i * 12.9898 + seed * 78.233) * 43758.5453;
        final f1 = h1 - h1.floorToDouble();
        final ang = -t * 2 * math.pi * dir + u * 2.6 * math.pi + (f1 - 0.5) * 0.4;
        final rad = r * (1.2 + 0.5 * u) + (f1 - 0.5) * r * 0.06;
        dust.add(c + Offset(math.cos(ang), math.sin(ang)) * rad);
      }
      canvas.drawPoints(
        ui.PointMode.points,
        dust,
        Paint()
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 1.6
          ..color = lighter(accent).withAlpha(110),
      );

      // stardust leaving the circle
      for (var i = 0; i < 14; i++) {
        final u = (t * 8 + i / 14.0) % 1.0;
        final ang = i * 2.39996 + u * 1.3;
        final p = c + Offset(math.cos(ang), math.sin(ang)) * (r * (1.02 + 0.5 * u));
        canvas.drawCircle(
          p,
          0.6 + 1.4 * (1 - u),
          Paint()..color = (i.isEven ? lighter(accent) : Colors.white).withAlpha((math.sin(u * math.pi) * 160).round()),
        );
      }

      // scanner light
      canvas.drawCircle(
        c,
        r * 1.12,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 9
          ..shader = SweepGradient(
            colors: [Colors.transparent, accent.withAlpha(80), Colors.transparent, Colors.transparent],
            stops: const [0.0, 0.1, 0.3, 1.0],
            transform: GradientRotation(t * 2 * math.pi * 3 * dir),
          ).createShader(Rect.fromCircle(center: c, radius: r * 1.12)),
      );

      // tick ring with a wave running round it
      const n = 72;
      for (var i = 0; i < n; i++) {
        final f = i / n;
        final a = -math.pi / 2 + f * 2 * math.pi;
        final major = i % 6 == 0;
        final wave = 0.5 + 0.5 * math.sin(f * 2 * math.pi * 5 + t * 2 * math.pi * 12 * dir);
        final r1 = r * 1.07;
        final r2 = r * (major ? 1.18 : 1.14) + wave * (0.3 + 0.7 * beat) * r * 0.06;
        var d = (f - (t * 2 * dir) % 1.0) % 1.0;
        if (d < 0) d += 1;
        final lit = d < 0.18 ? (1 - d / 0.18) : 0.0;
        canvas.drawLine(
          c + Offset(math.cos(a), math.sin(a)) * r1,
          c + Offset(math.cos(a), math.sin(a)) * r2,
          Paint()
            ..strokeCap = StrokeCap.round
            ..strokeWidth = 1.2
            ..color = Color.lerp(Colors.white.withAlpha(44), lighter(accent), math.max(lit, wave * 0.35))!,
        );
      }

      // satellite on the ring
      final sa = -math.pi / 2 + t * 2 * math.pi * 3 * dir;
      final sp = c + Offset(math.cos(sa), math.sin(sa)) * (r * 1.045);
      canvas.drawCircle(sp, 5, Paint()..color = accent.withAlpha(60));
      canvas.drawCircle(sp, 2.2, Paint()..color = lighter(accent));
    } else {
      // rim light
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8
          ..color = lighter(accent).withAlpha((90 + 110 * beat).round()),
      );
    }

    // three orbits, moons with trails (back half under the circle, front half over it)
    for (final o in _kMiniOrbs) {
      final a = r * o.scale;
      final b = a * o.ratio;
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate(o.tilt + seed * 0.35);
      canvas.drawArc(
        Rect.fromCenter(center: Offset.zero, width: 2 * a, height: 2 * b),
        front ? 0 : math.pi,
        math.pi,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = Colors.white.withAlpha(front ? 50 : 22),
      );
      final col = o.kind == 0 ? lighter(accent) : (o.kind == 1 ? Colors.white : const Color(0xFFFFC857));
      final th = o.phase + seed * 1.7 + t * 2 * math.pi * o.k;
      final dn = o.k > 0 ? 1.0 : -1.0;
      for (var j = 6; j >= 1; j--) {
        final tj = th - dn * j * 0.08;
        final sj = math.sin(tj);
        if ((sj > 0) != front) continue;
        canvas.drawCircle(Offset(a * math.cos(tj), b * sj), o.size * (1 - j / 9), Paint()..color = col.withAlpha((80 * (1 - j / 7)).round()));
      }
      final sn = math.sin(th);
      if ((sn > 0) == front) {
        final p = Offset(a * math.cos(th), b * sn);
        final sz = o.size * (1 + 0.35 * sn);
        canvas.drawCircle(p, sz * 2.3, Paint()..color = col.withAlpha(50));
        if (o.kind == 3) {
          canvas.drawOval(
            Rect.fromCenter(center: p, width: sz * 4.4, height: sz * 1.3),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.1
              ..color = col.withAlpha(180),
          );
        }
        canvas.drawCircle(p, sz, Paint()..color = col);
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _MiniOrbitPainter o) => o.t != t || o.accent != accent || o.front != front;
}

/// Soft merged glow behind the three circles, like the blob in the sketch.
class _GooPainter extends CustomPainter {
  final List<Offset> centers; // first one is the big circle
  final List<double> radii;
  final Color accent;
  const _GooPainter(this.centers, this.radii, this.accent);

  @override
  void paint(Canvas canvas, Size size) {
    final glow = Paint()
      ..color = accent.withAlpha(36)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 20);
    final neck = Paint()
      ..strokeCap = StrokeCap.round
      ..color = accent.withAlpha(26)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12);
    for (var i = 0; i < centers.length; i++) {
      canvas.drawCircle(centers[i], radii[i] * 1.03, glow);
      if (i > 0) {
        neck.strokeWidth = radii[i] * 1.2;
        canvas.drawLine(centers[0], centers[i], neck);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _GooPainter o) {
    if (o.accent != accent || o.centers.length != centers.length) return true;
    for (var i = 0; i < centers.length; i++) {
      if (o.centers[i] != centers[i] || o.radii[i] != radii[i]) return true;
    }
    return false;
  }
}

class _GroovePainter extends CustomPainter {
  const _GroovePainter();
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = Colors.black.withAlpha(38);
    for (var i = 0; i < 6; i++) {
      canvas.drawCircle(c, r * (0.36 + i * 0.105), p);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _Orb {
  final double tilt, ratio, scale, phase, size;
  final int k, kind;
  const _Orb(this.tilt, this.ratio, this.scale, this.k, this.phase, this.size, this.kind);
}

const List<_Orb> _kOrbs = <_Orb>[
  _Orb(-0.5, 0.34, 1.0, 3, 0.0, 4.2, 0),
  _Orb(0.62, 0.28, 0.95, -5, 1.7, 3.2, 1),
  _Orb(1.9, 0.22, 0.9, 7, 3.1, 2.6, 2),
  _Orb(-1.15, 0.30, 0.84, -2, 4.4, 5.4, 3),
];

class _OrbitPainter extends CustomPainter {
  final double prog;
  final Color accent;
  final double t; // 0..1 loop of the 48 second orbit animation
  final double amp; // 0..1 energy of the waveform under the playhead
  final double burst; // 0..1 track-change shockwave (1 = finished)
  final bool playing;
  final bool front; // true = only the front half of the orbits, drawn above the record
  final double loopA, loopB;
  final List<double> peaks;
  const _OrbitPainter(this.prog, this.accent, this.t, this.amp, this.burst, this.playing, this.front,
      {this.loopA = -1, this.loopB = -1, this.peaks = const <double>[]});

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final big = size.width / 2;
    if (!front) _back(canvas, c, big);
    _orbits(canvas, c, big);
  }

  void _back(Canvas canvas, Offset c, double big) {
    final r = big * 0.9;
    final bt = t * 48;
    final beat = playing ? math.pow(math.max(0.0, math.sin(bt * 2 * math.pi)), 6).toDouble() : 0.0;
    final pulse = amp * beat;

    // breathing halo
    final hr = big * (1 + 0.04 * pulse);
    canvas.drawCircle(
      c,
      hr,
      Paint()
        ..shader = RadialGradient(
          colors: [accent.withAlpha(0), accent.withAlpha((46 + 70 * pulse).round()), accent.withAlpha(0)],
          stops: const [0.55, 0.82, 1.0],
        ).createShader(Rect.fromCircle(center: c, radius: hr)),
    );

    // spiral galaxy dust, one slow retrograde turn every 48 s
    final rot = -t * 2 * math.pi;
    final dust = <Offset>[];
    final dust2 = <Offset>[];
    for (var arm = 0; arm < 2; arm++) {
      for (var i = 0; i < 70; i++) {
        final u = i / 69;
        final h1 = math.sin(i * 12.9898 + arm * 78.233) * 43758.5453;
        final h2 = math.sin(i * 39.3468 + arm * 11.135) * 24634.6345;
        final f1 = h1 - h1.floorToDouble();
        final f2 = h2 - h2.floorToDouble();
        final ang = rot + arm * math.pi + u * 2.8 * math.pi + (f1 - 0.5) * 0.4;
        final rad = big * (0.3 + 0.7 * u) + (f2 - 0.5) * big * 0.09;
        final p = c + Offset(math.cos(ang), math.sin(ang)) * rad;
        (f1 > 0.55 ? dust : dust2).add(p);
      }
    }
    canvas.drawPoints(
      ui.PointMode.points,
      dust,
      Paint()
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 2.0
        ..color = lighter(accent).withAlpha(120),
    );
    canvas.drawPoints(
      ui.PointMode.points,
      dust2,
      Paint()
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 1.2
        ..color = Colors.white.withAlpha(90),
    );

    // stardust fountain leaving the record, thicker when the music is loud
    if (playing) {
      final count = 18 + (amp * 32).round();
      final warm = Paint()..color = lighter(accent);
      final cold = Paint()..color = Colors.white;
      for (var i = 0; i < count; i++) {
        final u = (t * 8 + i / 50.0) % 1.0;
        final ang = i * 2.39996 + u * 1.3;
        final rad = big * (0.68 + 0.34 * u);
        final p = c + Offset(math.cos(ang), math.sin(ang)) * rad;
        final al = (math.sin(u * math.pi) * 170).round();
        final pa = (i.isEven ? warm : cold)..color = (i.isEven ? lighter(accent) : Colors.white).withAlpha(al);
        canvas.drawCircle(p, 0.7 + 1.7 * (1 - u), pa);
      }
    }

    // beat ripple leaving the record
    if (playing && amp > 0.45) {
      final ph = bt - bt.floorToDouble();
      canvas.drawCircle(
        c,
        r * (0.74 + 0.26 * ph),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = accent.withAlpha(((1 - ph) * 110 * amp).round()),
      );
    }

    // rim light on the record
    canvas.drawCircle(
      c,
      big * 0.66 + 1.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = lighter(accent).withAlpha((90 + 120 * pulse).round()),
    );

    // scanner light sweeping round the progress track
    final arcR = r * 0.81;
    canvas.drawCircle(
      c,
      arcR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 12
        ..shader = SweepGradient(
          colors: [Colors.transparent, accent.withAlpha(80), Colors.transparent, Colors.transparent],
          stops: const [0.0, 0.1, 0.3, 1.0],
          transform: GradientRotation(t * 2 * math.pi * 3),
        ).createShader(Rect.fromCircle(center: c, radius: arcR)),
    );

    // tick ring doubles as an equaliser: a wave of the waveform runs round it
    const n = 120;
    final lit = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.6
      ..color = lighter(accent);
    final dim = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.6
      ..color = Colors.white.withAlpha(46);
    for (var i = 0; i < n; i++) {
      final a = -math.pi / 2 + i / n * 2 * math.pi;
      final major = i % 10 == 0;
      final r1 = r * (major ? 0.855 : 0.9);
      var boost = 0.0;
      if (playing && peaks.isNotEmpty) {
        final idx = (((i / n + t * 2) % 1.0) * (peaks.length - 1)).round().clamp(0, peaks.length - 1);
        boost = peaks[idx].clamp(0.0, 1.0).toDouble() * (0.35 + 0.65 * beat) * r * 0.075;
      }
      final r2 = r * 0.955 + boost;
      final dir = Offset(math.cos(a), math.sin(a));
      canvas.drawLine(c + dir * r1, c + dir * r2, (i / n) <= prog ? lit : dim);
    }

    // progress arc with a comet tail
    final rect = Rect.fromCircle(center: c, radius: arcR);
    canvas.drawArc(
      rect,
      0,
      2 * math.pi,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = Colors.white.withAlpha(22),
    );
    if (prog > 0) {
      canvas.drawArc(
        rect,
        -math.pi / 2,
        2 * math.pi * prog,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 3.6
          ..color = accent,
      );
      final tail = math.min(prog, 0.10);
      const seg = 18;
      for (var i = 0; i < seg; i++) {
        final k = 1 - i / seg;
        final f0 = prog - tail * (i + 1) / seg;
        canvas.drawArc(
          rect,
          -math.pi / 2 + f0 * 2 * math.pi,
          tail / seg * 2 * math.pi + 0.01,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3.6 + 7 * k
            ..color = lighter(accent).withAlpha((120 * k * k).round()),
        );
      }
    }

    // A-B markers
    for (final m in <double>[loopA, loopB]) {
      if (m < 0) continue;
      final a = -math.pi / 2 + m * 2 * math.pi;
      canvas.drawCircle(c + Offset(math.cos(a), math.sin(a)) * arcR, 4, Paint()..color = const Color(0xFFFFC857));
    }

    // knob with a little lens flare
    final ka = -math.pi / 2 + prog * 2 * math.pi;
    final kp = c + Offset(math.cos(ka), math.sin(ka)) * arcR;
    canvas.drawCircle(kp, 12 + 4 * pulse, Paint()..color = accent.withAlpha(46));
    canvas.drawCircle(kp, 9 + 3 * pulse, Paint()..color = accent.withAlpha(70));
    final fl = Paint()
      ..strokeWidth = 1
      ..color = Colors.white.withAlpha((90 + 100 * pulse).round());
    canvas.drawLine(kp - const Offset(11, 0), kp + const Offset(11, 0), fl);
    canvas.drawLine(kp - const Offset(0, 11), kp + const Offset(0, 11), fl);
    canvas.drawCircle(kp, 5.5, Paint()..color = Colors.white);

    // satellite on the outer ring
    final sa = -math.pi / 2 + t * 2 * math.pi * 4;
    final sp = c + Offset(math.cos(sa), math.sin(sa)) * (big * 0.985);
    canvas.drawCircle(sp, 7, Paint()..color = accent.withAlpha(60));
    canvas.drawCircle(sp, 3, Paint()..color = lighter(accent));

    // track-change shockwave
    if (burst < 1) {
      final e = Curves.easeOut.transform(burst);
      canvas.drawCircle(
        c,
        big * (0.3 + 0.7 * e),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1 + 4 * (1 - burst)
          ..color = lighter(accent).withAlpha(((1 - burst) * 170).round()),
      );
      final e2 = Curves.easeOut.transform((burst * 1.25 - 0.25).clamp(0.0, 1.0).toDouble());
      canvas.drawCircle(
        c,
        big * (0.3 + 0.7 * e2),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = Colors.white.withAlpha(((1 - burst) * 90).round()),
      );
    }
  }

  void _orbits(Canvas canvas, Offset c, double big) {
    final hsl = HSLColor.fromColor(accent);
    final tint = hsl.withHue((hsl.hue + 150) % 360).withSaturation(0.8).withLightness(0.72).toColor();
    for (final o in _kOrbs) {
      final a = big * o.scale;
      final b = a * o.ratio;
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate(o.tilt);
      canvas.drawArc(
        Rect.fromCenter(center: Offset.zero, width: 2 * a, height: 2 * b),
        front ? 0 : math.pi,
        math.pi,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = Colors.white.withAlpha(front ? 46 : 20),
      );
      final col = o.kind == 0
          ? lighter(accent)
          : (o.kind == 1 ? Colors.white : (o.kind == 2 ? tint : const Color(0xFFFFC857)));
      final th = o.phase + t * 2 * math.pi * o.k;
      final dirn = o.k > 0 ? 1.0 : -1.0;

      // comet-style trail behind the moon
      for (var j = 7; j >= 1; j--) {
        final tj = th - dirn * j * 0.07;
        final sj = math.sin(tj);
        if ((sj > 0) != front) continue;
        canvas.drawCircle(
          Offset(a * math.cos(tj), b * sj),
          o.size * (1 - j / 10) * (1 + 0.3 * sj),
          Paint()..color = col.withAlpha((80 * (1 - j / 8)).round()),
        );
      }

      final sn = math.sin(th);
      if ((sn > 0) == front) {
        final p = Offset(a * math.cos(th), b * sn);
        final sz = o.size * (1 + 0.35 * sn);
        canvas.drawCircle(p, sz * 2.4, Paint()..color = col.withAlpha(50));
        if (o.kind == 3) {
          canvas.drawOval(
            Rect.fromCenter(center: p, width: sz * 4.4, height: sz * 1.3),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.2
              ..color = col.withAlpha(180),
          );
        }
        canvas.drawCircle(p, sz, Paint()..color = col);
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _OrbitPainter o) =>
      o.prog != prog ||
      o.t != t ||
      o.accent != accent ||
      o.amp != amp ||
      o.burst != burst ||
      o.playing != playing ||
      o.loopA != loopA ||
      o.loopB != loopB ||
      !identical(o.peaks, peaks);
}

// ------------------------------------------------------------------ Galaxy field (full-screen backdrop)

class _Star {
  final double x, y, size, phase;
  final int layer, cycles, kind;
  const _Star(this.x, this.y, this.size, this.phase, this.kind, this.layer, this.cycles);
}

final List<_Star> _kStars = () {
  final r = math.Random(7);
  return List<_Star>.generate(170, (int i) {
    final layer = r.nextInt(3);
    return _Star(
      r.nextDouble(),
      r.nextDouble(),
      0.6 + layer * 0.45 + r.nextDouble() * 0.3,
      r.nextDouble() * 2 * math.pi,
      r.nextInt(4),
      layer,
      60 + r.nextInt(120),
    );
  });
}();

class _GalaxyField extends StatefulWidget {
  final AppState state;
  final Color accent;
  const _GalaxyField({required this.state, required this.accent});
  @override
  State<_GalaxyField> createState() => _GalaxyFieldState();
}

class _GalaxyFieldState extends State<_GalaxyField> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 600));
  AppState get s => widget.state;

  @override
  void initState() {
    super.initState();
    s.addListener(_sync);
    _sync();
  }

  void _sync() {
    if (s.playing && !_c.isAnimating) {
      _c.repeat();
    } else if (!s.playing && _c.isAnimating) {
      _c.stop();
    }
  }

  @override
  void dispose() {
    s.removeListener(_sync);
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _c,
        builder: (BuildContext context, Widget? _) => CustomPaint(
          size: Size.infinite,
          painter: _GalaxyPainter(_c.value, widget.accent, s.playing),
        ),
      ),
    );
  }
}

class _GalaxyPainter extends CustomPainter {
  final double t; // 0..1 over 600 s
  final Color accent;
  final bool playing;
  const _GalaxyPainter(this.t, this.accent, this.playing);

  void _spiral(Canvas canvas, Size size, Color warm, Color cool) {
    final w = size.width, h = size.height;
    canvas.save();
    canvas.translate(w * 0.5, h * 0.36);
    canvas.rotate(-0.5);
    canvas.scale(1, 0.5);
    final rad0 = w * 0.95;
    final rot = t * 2 * math.pi * 3; // one turn every 200 s
    canvas.drawCircle(
      Offset.zero,
      rad0 * 0.3,
      Paint()
        ..shader = RadialGradient(
          colors: [const Color(0xFFFFE8C0).withAlpha(70), warm.withAlpha(26), warm.withAlpha(0)],
        ).createShader(Rect.fromCircle(center: Offset.zero, radius: rad0 * 0.3)),
    );
    final core = <Offset>[];
    final arm = <Offset>[];
    final outer = <Offset>[];
    for (var a = 0; a < 3; a++) {
      for (var i = 0; i < 110; i++) {
        final u = i / 109;
        final h1 = math.sin(i * 12.9898 + a * 78.233) * 43758.5453;
        final h2 = math.sin(i * 39.3468 + a * 11.135) * 24634.6345;
        final f1 = h1 - h1.floorToDouble();
        final f2 = h2 - h2.floorToDouble();
        final ang = rot + a * 2 * math.pi / 3 + u * 3.6 + (f1 - 0.5) * 0.5 * (0.4 + u);
        final rad = rad0 * (0.06 + 0.94 * math.pow(u, 0.85)) + (f2 - 0.5) * rad0 * 0.05;
        final p = Offset(math.cos(ang) * rad, math.sin(ang) * rad);
        (u < 0.25 ? core : (u < 0.65 ? arm : outer)).add(p);
      }
    }
    canvas.drawPoints(
      ui.PointMode.points,
      core,
      Paint()
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 2.2
        ..color = const Color(0xFFFFE8C0).withAlpha(150),
    );
    canvas.drawPoints(
      ui.PointMode.points,
      arm,
      Paint()
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 1.8
        ..color = lighter(accent).withAlpha(120),
    );
    canvas.drawPoints(
      ui.PointMode.points,
      outer,
      Paint()
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 1.4
        ..color = lighter(cool).withAlpha(90),
    );
    canvas.restore();
  }

  void _shoot(Canvas canvas, Size size, double secs, double period, double dur, int seed, double lenF, Color headCol, double sw) {
    final slot = (secs / period).floor();
    final local = secs - slot * period;
    if (local >= dur) return;
    final w = size.width, h = size.height;
    final r = math.Random(slot * 97 + seed);
    final start = Offset(w * (0.25 + 0.75 * r.nextDouble()), h * (0.04 + 0.35 * r.nextDouble()));
    final ang = math.pi * (0.62 + 0.18 * r.nextDouble());
    final dir = Offset(math.cos(ang), math.sin(ang));
    final len = h * lenF;
    final p = local / dur;
    final head = start + dir * (len * p);
    final tail = head - dir * (len * 0.35 * math.sin(p * math.pi));
    final al = math.sin(p * math.pi);
    canvas.drawLine(
      tail,
      head,
      Paint()
        ..strokeCap = StrokeCap.round
        ..strokeWidth = sw
        ..shader = ui.Gradient.linear(tail, head, [headCol.withAlpha(0), headCol.withAlpha((230 * al).round())]),
    );
    if (sw > 2.5) canvas.drawCircle(head, sw * 2.2, Paint()..color = headCol.withAlpha((70 * al).round()));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    if (w <= 0 || h <= 0) return;
    final hsl = HSLColor.fromColor(accent);
    final warm = hsl.withHue((hsl.hue + 70) % 360).withSaturation(0.7).withLightness(0.5).toColor();
    final cool = hsl.withHue((hsl.hue + 200) % 360).withSaturation(0.7).withLightness(0.45).toColor();

    // drifting nebula clouds
    void cloud(Offset ctr, double rad, Color col, int alpha) {
      canvas.drawCircle(
        ctr,
        rad,
        Paint()..shader = RadialGradient(colors: [col.withAlpha(alpha), col.withAlpha(0)]).createShader(Rect.fromCircle(center: ctr, radius: rad)),
      );
    }

    final tt = t * 2 * math.pi;
    cloud(Offset(w * (0.5 + 0.32 * math.sin(tt * 1 + 0.4)), h * (0.28 + 0.12 * math.cos(tt * 2))), w * 0.95, accent, 52);
    cloud(Offset(w * (0.5 + 0.38 * math.cos(tt * 2 + 1.3)), h * (0.55 + 0.14 * math.sin(tt * 1 + 2.0))), w * 0.85, warm, 34);
    cloud(Offset(w * (0.5 + 0.30 * math.sin(tt * 3 + 2.6)), h * (0.78 + 0.08 * math.cos(tt * 2 + 0.7))), w * 0.8, cool, 34);

    // the spiral galaxy behind the deck
    _spiral(canvas, size, warm, cool);

    // stars: three parallax layers, each drifting down at a different speed, twinkling
    const tints = <Color>[Colors.white, Color(0xFFBFD4FF), Color(0xFFFFE2B8)];
    for (final st in _kStars) {
      final y = (st.y + t * (st.layer + 1)) % 1.0;
      final tw = 0.55 + 0.45 * math.sin(st.phase + t * 2 * math.pi * st.cycles);
      final a = (50 + 170 * tw * (st.layer + 1) / 3).clamp(0, 255).round();
      final col = st.kind < 3 ? tints[st.kind] : lighter(accent);
      final p = Offset(st.x * w, y * h);
      if (st.layer == 2) canvas.drawCircle(p, st.size * 3.2, Paint()..color = col.withAlpha((a * 0.18).round()));
      canvas.drawCircle(p, st.size, Paint()..color = col.withAlpha(a));
      if (st.layer == 2 && tw > 0.9) {
        final sp = Paint()
          ..strokeWidth = 0.8
          ..color = col.withAlpha(a);
        final l = st.size * 5;
        canvas.drawLine(p - Offset(l, 0), p + Offset(l, 0), sp);
        canvas.drawLine(p - Offset(0, l), p + Offset(0, l), sp);
      }
    }

    // shooting stars and an occasional bright comet while music plays
    if (playing) {
      final secs = t * 600;
      _shoot(canvas, size, secs, 11, 1.2, 13, 0.28, Colors.white, 1.8);
      _shoot(canvas, size, secs, 17, 1.0, 71, 0.22, const Color(0xFFBFD4FF), 1.5);
      _shoot(canvas, size, secs, 37, 2.6, 5, 0.5, lighter(accent), 3.2);
    }
  }

  @override
  bool shouldRepaint(covariant _GalaxyPainter o) => o.t != t || o.accent != accent || o.playing != playing;
}


/// The cover's picture size, read from the saved cover file, with where the cover came from and how big the file is.
class _CoverFacts extends StatefulWidget {
  final dynamic file; // the cover file, or null
  final String source, sizeText;
  const _CoverFacts({required this.file, required this.source, required this.sizeText});

  @override
  State<_CoverFacts> createState() => _CoverFactsState();
}

class _CoverFactsState extends State<_CoverFacts> {
  String _dims = '';

  @override
  void initState() {
    super.initState();
    _read();
  }

  @override
  void didUpdateWidget(covariant _CoverFacts old) {
    super.didUpdateWidget(old);
    if (old.file?.path != widget.file?.path) {
      _dims = '';
      _read();
    }
  }

  Future<void> _read() async {
    final f = widget.file;
    if (f == null) return;
    try {
      final bytes = await f.readAsBytes();
      final img = await decodeImageFromList(bytes);
      final text = '${img.width} × ${img.height} px';
      img.dispose();
      if (mounted && widget.file?.path == f.path) setState(() => _dims = text);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    Widget line(String k, String v) => Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 62, child: Text(k, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Colors.white.withAlpha(125)))),
              Expanded(child: Text(v, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white))),
            ],
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        line('Source', widget.source),
        if (widget.file != null) line('Picture', _dims.isEmpty ? '…' : _dims),
        if (widget.file != null) line('File', widget.sizeText),
      ],
    );
  }
}


// ---------------------------------------------------------------- Orbit stage and galaxy for any player (the YouTube player uses these)

/// The drifting stars behind the player. [playing] decides if they move.
class GalaxyBackdrop extends StatefulWidget {
  final bool playing;
  final Color accent;
  const GalaxyBackdrop({super.key, required this.playing, required this.accent});
  @override
  State<GalaxyBackdrop> createState() => _GalaxyBackdropState();
}

class _GalaxyBackdropState extends State<GalaxyBackdrop> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 600));

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(covariant GalaxyBackdrop old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    if (widget.playing && !_c.isAnimating) {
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
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _c,
        builder: (BuildContext context, Widget? _) => CustomPaint(
          size: Size.infinite,
          painter: _GalaxyPainter(_c.value, widget.accent, widget.playing),
        ),
      ),
    );
  }
}

/// The orbit deck without any link to the library: a record with the song's picture, a progress ring you can
/// touch or drag to seek, orbiting moons and one "next song" circle. The caller gives the picture and the progress.
class OrbitStage extends StatefulWidget {
  final Color accent;
  final bool playing;
  final double prog; // 0..1
  final bool canSeek;
  final String trackId; // changes with every song and plays the burst
  final List<double> peaks;
  final Widget art; // fills the record
  final Widget? nextArt; // fills the next-song circle, or null for no circle
  final String nextTitle;
  final VoidCallback? onNext;
  final VoidCallback onToggle; // tap on the record
  final ValueChanged<double> onSeek; // 0..1, when the ring is tapped or a drag ends
  final Widget? badge; // small card at the right of the record
  const OrbitStage({
    super.key,
    required this.accent,
    required this.playing,
    required this.prog,
    required this.canSeek,
    required this.trackId,
    required this.art,
    required this.onToggle,
    required this.onSeek,
    this.peaks = const <double>[],
    this.nextArt,
    this.nextTitle = '',
    this.onNext,
    this.badge,
  });
  @override
  State<OrbitStage> createState() => _OrbitStageState();
}

class _OrbitStageState extends State<OrbitStage> with TickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 48));
  late final AnimationController _burst = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));
  double? _drag;

  static const Offset _u1 = Offset(-0.32, 0.38); // next song, lower left (in units of the big circle's diameter)
  static const double _ur = 0.20; // radius of the next-song circle

  @override
  void initState() {
    super.initState();
    _burst.value = 1.0;
    _syncPlay();
  }

  @override
  void didUpdateWidget(covariant OrbitStage old) {
    super.didUpdateWidget(old);
    if (old.trackId != widget.trackId) _burst.forward(from: 0);
    _syncPlay();
  }

  void _syncPlay() {
    if (widget.playing && !_c.isAnimating) {
      _c.repeat();
    } else if (!widget.playing && _c.isAnimating) {
      _c.stop();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    _burst.dispose();
    super.dispose();
  }

  bool _onRing(Offset p, double d) => (p - Offset(d / 2, d / 2)).distance > d * 0.345;

  double _fracAt(Offset p, double d) {
    var a = math.atan2(p.dy - d / 2, p.dx - d / 2) + math.pi / 2;
    if (a < 0) a += 2 * math.pi;
    return (a / (2 * math.pi)).clamp(0.0, 1.0).toDouble();
  }

  double _ampAt(double prog) {
    final p = widget.peaks;
    if (p.isEmpty) return 0.6;
    final i = (prog * (p.length - 1)).round().clamp(0, p.length - 1);
    return p[i].clamp(0.0, 1.0).toDouble();
  }

  Widget _disc(double dd, Color accent) {
    return Container(
      width: dd,
      height: dd,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0xFF12121A),
        boxShadow: [BoxShadow(color: accent.withAlpha(90), blurRadius: 40, spreadRadius: -6)],
      ),
      child: ClipOval(
        child: Stack(
          fit: StackFit.expand,
          children: [
            widget.art,
            const Positioned.fill(child: CustomPaint(painter: _GroovePainter())),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: SweepGradient(
                    colors: [
                      Colors.transparent,
                      Colors.white.withAlpha(34),
                      Colors.transparent,
                      Colors.transparent,
                      Colors.white.withAlpha(26),
                      Colors.transparent,
                    ],
                    stops: const [0.0, 0.07, 0.2, 0.5, 0.57, 0.7],
                  ),
                ),
              ),
            ),
            Center(
              child: Container(
                width: dd * 0.17,
                height: dd * 0.17,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFF08080C),
                  border: Border.all(color: Colors.white.withAlpha(60), width: 1.5),
                ),
                child: Center(
                  child: Container(
                    width: dd * 0.04,
                    height: dd * 0.04,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: accent.withAlpha(200)),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _bubble(double size) {
    final accent = widget.accent;
    final k = (size / 130).clamp(1.0, 1.9).toDouble();
    return AnimatedBuilder(
      animation: _c,
      builder: (BuildContext context, Widget? child) => Transform.translate(
        offset: Offset(0, 3.5 * math.sin(_c.value * 2 * math.pi * 4 + 1)),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            IgnorePointer(child: CustomPaint(size: Size.square(size), painter: _MiniOrbitPainter(_c.value, accent, false, 1))),
            child!,
            IgnorePointer(child: CustomPaint(size: Size.square(size), painter: _MiniOrbitPainter(_c.value, accent, true, 1))),
          ],
        ),
      ),
      child: GestureDetector(
        onTap: widget.onNext,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: const Color(0xFF25252A),
            border: Border.all(color: Colors.white.withAlpha(70), width: 1.3),
          ),
          child: ClipOval(
            child: Stack(
              fit: StackFit.expand,
              children: [
                AnimatedBuilder(
                  animation: _c,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      widget.nextArt ?? const SizedBox.shrink(),
                      const Positioned.fill(child: CustomPaint(painter: _GroovePainter())),
                    ],
                  ),
                  builder: (BuildContext context, Widget? child) => Transform.rotate(angle: _c.value * 2 * math.pi * 2, child: child),
                ),
                Center(
                  child: Container(
                    width: size * 0.15,
                    height: size * 0.15,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: const Color(0xFF08080C),
                      border: Border.all(color: Colors.white.withAlpha(60), width: 1.2),
                    ),
                  ),
                ),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    padding: EdgeInsets.only(bottom: size * 0.09),
                    child: Container(
                      constraints: BoxConstraints(maxWidth: size * 0.74),
                      padding: EdgeInsets.symmetric(horizontal: 8 * k, vertical: 3 * k),
                      decoration: BoxDecoration(color: Colors.black.withAlpha(150), borderRadius: BorderRadius.circular(10 * k)),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('NEXT', style: TextStyle(fontSize: 8.5 * k, letterSpacing: 1.3, fontWeight: FontWeight.w900, color: lighter(accent))),
                          Text(
                            widget.nextTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 10.5 * k, fontWeight: FontWeight.w800, color: Colors.white),
                          ),
                        ],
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
  }

  Widget _bigDeck(double d, Color accent) {
    final both = Listenable.merge(<Listenable>[_c, _burst]);
    final prog = (_drag ?? widget.prog).clamp(0.0, 1.0).toDouble();
    final amp = _ampAt(prog);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (TapUpDetails u) {
        if (_onRing(u.localPosition, d)) {
          if (widget.canSeek) widget.onSeek(_fracAt(u.localPosition, d));
        } else {
          HapticFeedback.selectionClick();
          widget.onToggle();
        }
      },
      onPanStart: (DragStartDetails u) {
        if (widget.canSeek && _onRing(u.localPosition, d)) setState(() => _drag = _fracAt(u.localPosition, d));
      },
      onPanUpdate: (DragUpdateDetails u) {
        if (_drag != null) setState(() => _drag = _fracAt(u.localPosition, d));
      },
      onPanEnd: (DragEndDetails u) {
        final f = _drag;
        setState(() => _drag = null);
        if (f != null && widget.canSeek) widget.onSeek(f);
      },
      onPanCancel: () => setState(() => _drag = null),
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          RepaintBoundary(
            child: AnimatedBuilder(
              animation: both,
              builder: (BuildContext context, Widget? _) => CustomPaint(
                size: Size.square(d),
                painter: _OrbitPainter(prog, accent, _c.value, amp, _burst.value, widget.playing, false, peaks: widget.peaks),
              ),
            ),
          ),
          AnimatedBuilder(
            animation: both,
            child: _disc(d * 0.66, accent),
            builder: (BuildContext context, Widget? child) {
              final b = Curves.easeOutBack.transform(_burst.value.clamp(0.0, 1.0).toDouble());
              return Transform.scale(
                scale: 0.8 + 0.2 * b,
                child: Transform.rotate(angle: _c.value * 2 * math.pi * 2, child: child),
              );
            },
          ),
          IgnorePointer(
            child: RepaintBoundary(
              child: AnimatedBuilder(
                animation: _c,
                builder: (BuildContext context, Widget? _) => CustomPaint(
                  size: Size.square(d),
                  painter: _OrbitPainter(0, accent, _c.value, 0, 1, widget.playing, true),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final accent = widget.accent;
    final has1 = widget.nextArt != null;
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints box) {
        final w = box.maxWidth, h = box.maxHeight;
        var x0 = -0.5, x1 = 0.5, y0 = -0.5, y1 = 0.5;
        if (has1) {
          x0 = math.min(x0, _u1.dx - _ur);
          y1 = math.max(y1, _u1.dy + _ur);
        }
        final d = math.max(80.0, math.min(math.min(w / (x1 - x0), h / (y1 - y0)), 640.0)).toDouble();
        final cx = (w - d * (x1 - x0)) / 2 - d * x0;
        final cy = (h - d * (y1 - y0)) / 2 - d * y0;
        final rs = d * _ur;
        final big = Offset(cx, cy);
        final c1 = big + _u1 * d;

        return SizedBox(
          width: w,
          height: h,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: IgnorePointer(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _GooPainter(<Offset>[big, if (has1) c1], <double>[d / 2, if (has1) rs], accent),
                    ),
                  ),
                ),
              ),
              if (has1) Positioned(left: c1.dx - rs, top: c1.dy - rs, width: rs * 2, height: rs * 2, child: _bubble(rs * 2)),
              Positioned(left: cx - d / 2, top: cy - d / 2, width: d, height: d, child: _CircleHit(child: _bigDeck(d, accent))),
              if (widget.badge != null) Positioned(right: w - (cx + d / 2), top: cy - d / 2, child: widget.badge!),
            ],
          ),
        );
      },
    );
  }
}


/// A round dark button for the merged deck.
class _DeckCirc extends StatelessWidget {
  final double size, iconSize;
  final FaIconData icon;
  final bool dim;
  final Color? ring, glow;
  final String tooltip;
  final VoidCallback onTap;
  const _DeckCirc({required this.size, required this.icon, required this.iconSize, required this.tooltip, required this.onTap, this.dim = false, this.ring, this.glow});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        shape: const CircleBorder(),
        child: Ink(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.black.withAlpha(dim ? 90 : 170),
            border: Border.all(color: ring ?? Colors.white.withAlpha(36), width: ring != null ? 2 : 1),
            boxShadow: [BoxShadow(color: (glow ?? Colors.black).withAlpha(glow != null ? 110 : 100), blurRadius: glow != null ? 24 : 12)],
          ),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(width: size, height: size, child: FaIcon(icon, size: iconSize, color: Colors.white.withAlpha(dim ? 160 : 255))),
          ),
        ),
      ),
    );
  }
}
