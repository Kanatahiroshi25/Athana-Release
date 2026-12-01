import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../app_state.dart';
import '../design.dart';
import '../models.dart';
import '../widgets.dart';
import '../fa.dart';

// The Library menu: a wide "All Songs" tile, orbit tiles for your pinned categories, and a row of
// pills for everything else. Every tile is a plain labelled tap. The orbits are decoration; they
// stop in Performance mode and when "Reduce animations" is on.

const Color _kGold = Color(0xFFFFC857);

class MenuCat {
  final String name;
  final FaIconData icon;
  final Color color;
  final int count;
  final VoidCallback onTap;
  const MenuCat(this.name, this.icon, this.color, this.count, this.onTap);
}

class LibraryMenu extends StatefulWidget {
  final AppState state;
  final List<MenuCat> shown; // your pinned tiles, in your order
  final List<MenuCat> more; // everything else, shown as pills
  final List<Track> pool; // recent songs: where the orbiting covers come from
  final List<Track> songs; // all songs: where the orbiting artists come from
  final String heroSub;
  final int cols; // how many tiles per row (the Library screen decides, from the screen size)
  final VoidCallback onCustomize;
  const LibraryMenu({
    super.key,
    required this.state,
    required this.shown,
    required this.more,
    required this.pool,
    required this.songs,
    required this.heroSub,
    required this.cols,
    required this.onCustomize,
  });

  @override
  State<LibraryMenu> createState() => _LibraryMenuState();
}

class _LibraryMenuState extends State<LibraryMenu> with SingleTickerProviderStateMixin {
  // One slow clock drives every orbit. 120 s long, and every orbit makes a whole number of turns
  // in it, so the loop has no visible jump.
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 120));
  String _coverKey = '';
  List<String> _covers = <String>[];
  String _artistKey = '';
  List<String> _artists = <String>[];

  @override
  void initState() {
    super.initState();
    kLook.addListener(_look);
    _look();
  }

  void _look() {
    final l = kLook.value;
    if (l.lite || l.calm) {
      if (_c.isAnimating) _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    kLook.removeListener(_look);
    _c.dispose();
    super.dispose();
  }

  List<String> _coverPool() {
    final pool = widget.pool;
    final key = '${pool.length}|${pool.isEmpty ? '' : (pool.first.art ?? '')}';
    if (key == _coverKey) return _covers;
    final seen = <String>{};
    final out = <String>[];
    for (final t in pool) {
      final a = t.art;
      if (a == null || a.isEmpty || !seen.add(a)) continue;
      if (coverFile(a) == null) continue;
      out.add(a);
      if (out.length >= 12) break;
    }
    _coverKey = key;
    _covers = out;
    return out;
  }

  List<String> _topArtists() {
    final songs = widget.songs;
    final key = '${songs.length}';
    if (key == _artistKey) return _artists;
    final counts = <String, int>{};
    for (final t in songs) {
      final a = t.artist.trim();
      if (a.isEmpty) continue;
      counts[a] = (counts[a] ?? 0) + 1;
    }
    final es = counts.entries.toList()..sort((MapEntry<String, int> a, MapEntry<String, int> b) => b.value.compareTo(a.value));
    _artistKey = key;
    _artists = es.take(4).map((MapEntry<String, int> e) => e.key).toList();
    return _artists;
  }

  @override
  Widget build(BuildContext context) {
    final shown = widget.shown;
    final heroIdx = shown.indexWhere((MenuCat c) => c.name == 'All Songs');
    final hero = heroIdx >= 0 ? shown[heroIdx] : null;
    final grid = <MenuCat>[
      for (var i = 0; i < shown.length; i++)
        if (i != heroIdx) shown[i],
    ];
    final covers = _coverPool();
    final artists = _topArtists();
    final cols = math.max(1, widget.cols);
    return ValueListenableBuilder<Look>(
      valueListenable: kLook,
      builder: (BuildContext context, Look look, Widget? _) {
        final lite = look.lite;
        final still = look.lite || look.calm;
        final playing = widget.state.playing;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _label('BROWSE', action: 'Customize', onAction: widget.onCustomize),
            if (hero != null) ...[
              _Hero(cat: hero, sub: widget.heroSub, anim: _c, playing: playing, still: still, lite: lite, onTap: () => _tap(hero.onTap)),
              const SizedBox(height: 8),
            ],
            for (var i = 0; i < grid.length; i += cols)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: SizedBox(
                  height: 128,
                  child: Row(
                    children: [
                      for (var j = 0; j < math.min(cols, grid.length - i); j++) ...[
                        if (j > 0) const SizedBox(width: 8),
                        Expanded(
                          child: _OrbitTile(
                            cat: grid[i + j],
                            index: i + j,
                            anim: _c,
                            playing: playing,
                            still: still,
                            lite: lite,
                            covers: _coversFor(covers, i + j),
                            names: (grid[i + j].name == 'Artists' || grid[i + j].name == 'Album Artists') ? artists : const <String>[],
                            onTap: () => _tap(grid[i + j].onTap),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            if (widget.more.isNotEmpty) ...[
              _label('MORE WAYS TO BROWSE'),
              Wrap(spacing: 8, runSpacing: 8, children: [for (final c in widget.more) _pill(c)]),
            ],
          ],
        );
      },
    );
  }

  List<String> _coversFor(List<String> all, int index) {
    if (all.isEmpty) return const <String>[];
    final n = math.min(4, all.length);
    return <String>[for (var k = 0; k < n; k++) all[(index * 2 + k) % all.length]];
  }

  void _tap(VoidCallback go) {
    tapFeedback(widget.state);
    go();
  }

  Widget _label(String t, {String? action, VoidCallback? onAction}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 10, 2, 10),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(t, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.5, color: Colors.white.withAlpha(kTextTertiaryAlpha))),
          if (action != null)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onAction,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: Text(action, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: lighter(accentOf(widget.state)))),
              ),
            ),
        ],
      ),
    );
  }

  Widget _pill(MenuCat c) {
    final gold = c.name == 'Hi-Res';
    return Material(
      color: Colors.white.withAlpha(13),
      shape: StadiumBorder(side: BorderSide(color: gold ? _kGold.withAlpha(100) : Colors.white.withAlpha(24))),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: () => _tap(c.onTap),
        child: SizedBox(
          height: 48, // minimum touch target (was 38)
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                FaIcon(c.icon, size: 14, color: c.color),
                const SizedBox(width: 7),
                Text(c.name, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: gold ? const Color(0xFFFFD88A) : Colors.white.withAlpha(225))),
                const SizedBox(width: 7),
                Text('${c.count}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: Colors.white.withAlpha(kTextTertiaryAlpha))),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ shared effects

const double _tau = math.pi * 2;

Color _al(Color c, double o) {
  final v = o < 0 ? 0.0 : (o > 1 ? 1.0 : o);
  return c.withAlpha((v * 255).round());
}

Color _shift(Color c, double deg) {
  final h = HSLColor.fromColor(c);
  return h.withHue((h.hue + deg) % 360).toColor();
}

class _Star {
  final double x, y, r, phase;
  final int k; // twinkles per 120 s (a whole number, so the loop is seamless)
  const _Star(this.x, this.y, this.r, this.phase, this.k);
}

final Map<int, List<_Star>> _starCache = <int, List<_Star>>{};

List<_Star> _starsFor(int seed, int count) {
  return _starCache.putIfAbsent(seed * 1000 + count, () {
    final r = math.Random(seed * 7919 + 13);
    return <_Star>[for (var i = 0; i < count; i++) _Star(r.nextDouble(), r.nextDouble(), 0.5 + r.nextDouble() * 0.9, r.nextDouble() * _tau, 20 + r.nextInt(50))];
  });
}

void _drawStars(Canvas canvas, Size size, double t, List<_Star> stars, Color tint) {
  final base = Color.lerp(Colors.white, tint, 0.35) ?? Colors.white;
  for (final s in stars) {
    final a = 0.18 + 0.5 * (0.5 + 0.5 * math.sin(t * _tau * s.k + s.phase));
    final p = Offset(s.x * size.width, s.y * size.height);
    canvas.drawCircle(p, s.r, Paint()..color = _al(base, a));
    if (s.r > 1.1 && a > 0.5) {
      final l = s.r * 3.2;
      final lp = Paint()
        ..strokeWidth = 0.7
        ..color = _al(Colors.white, a * 0.7);
      canvas.drawLine(p - Offset(l, 0), p + Offset(l, 0), lp);
      canvas.drawLine(p - Offset(0, l), p + Offset(0, l), lp);
    }
  }
}

/// Faint lines between stars that sit close together, like a constellation.
void _drawConstellation(Canvas canvas, Size size, double t, Color tint) {
  final stars = _starsFor(0, 44);
  final pts = <Offset>[for (var i = 0; i < 22; i++) Offset(stars[i].x * size.width, stars[i].y * size.height)];
  final p = Paint()..strokeWidth = 0.7;
  for (var i = 0; i < pts.length; i++) {
    for (var j = i + 1; j < pts.length; j++) {
      final d = (pts[i] - pts[j]).distance;
      if (d > 66) continue;
      final pulse = 0.6 + 0.4 * math.sin(t * _tau * 12 + i + j);
      p.color = _al(tint, (1 - d / 66) * 0.2 * pulse);
      canvas.drawLine(pts[i], pts[j], p);
    }
  }
}

/// Two slow ribbons of light, like an aurora, drifting across the tile.
void _drawAurora(Canvas canvas, Size size, double t, Color c, int seed, {double amp = 9, double band = 26, double alpha = 0.2}) {
  for (var k = 0; k < 2; k++) {
    final col = k == 0 ? lighter(c) : _shift(lighter(c), 55);
    final base = size.height * (k == 0 ? 0.30 : 0.62);
    final ph = t * _tau * (k == 0 ? 3 : -4) + seed * 1.7 + k * 2.1;
    const steps = 16;
    final ys = <double>[
      for (var s = 0; s <= steps; s++) base + math.sin(s / steps * _tau * 1.3 + ph) * amp + math.sin(s / steps * _tau * 2.6 - ph * 2) * amp * 0.45,
    ];
    final path = Path()..moveTo(0, ys[0]);
    for (var s = 1; s <= steps; s++) {
      path.lineTo(size.width * s / steps, ys[s]);
    }
    for (var s = steps; s >= 0; s--) {
      path.lineTo(size.width * s / steps, ys[s] + band);
    }
    path.close();
    canvas.drawPath(
      path,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, base - amp * 1.5),
          Offset(0, base + band + amp * 1.5),
          <Color>[_al(col, 0), _al(col, alpha), _al(col, 0)],
          const <double>[0, 0.5, 1],
        ),
    );
  }
}

/// A band of light that sweeps across the tile every ten seconds or so.
void _drawGlint(Canvas canvas, Size size, double t, int index) {
  final p = (t * 10 + index * 0.23) % 1.0;
  const span = 0.16;
  if (p >= span) return;
  final q = p / span;
  final x = -50 + q * (size.width + 100);
  final lean = size.height * 0.5;
  final path = Path()
    ..moveTo(x + lean, 0)
    ..lineTo(x + lean + 26, 0)
    ..lineTo(x + 26, size.height)
    ..lineTo(x, size.height)
    ..close();
  final f = math.sin(q * math.pi);
  canvas.drawPath(
    path,
    Paint()
      ..shader = ui.Gradient.linear(
        Offset(x, 0),
        Offset(x + lean + 26, 0),
        <Color>[_al(Colors.white, 0), _al(Colors.white, 0.2 * f), _al(Colors.white, 0)],
        const <double>[0, 0.5, 1],
      ),
  );
}

/// A shooting star every ten seconds or so, a different moment on every tile.
void _drawShooting(Canvas canvas, Size size, double t, int index) {
  final p = (t * 12 + index * 0.37) % 1.0;
  const span = 0.13;
  if (p >= span) return;
  final q = p / span;
  const dir = Offset(-0.82, 0.57);
  final start = Offset(size.width * (0.55 + 0.4 * ((index * 0.37) % 1.0)), -10);
  final head = start + dir * (q * size.width);
  final tail = head - dir * 54;
  final fade = math.sin(q * math.pi);
  canvas.drawLine(
    tail,
    head,
    Paint()
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..shader = ui.Gradient.linear(tail, head, <Color>[_al(Colors.white, 0), _al(Colors.white, 0.9 * fade)]),
  );
  canvas.drawCircle(head, 1.6, Paint()..color = _al(Colors.white, fade));
}

/// Two points of light that travel around the edge of the tile, one each way.
void _drawRim(Canvas canvas, Size size, double t, Color c, int index) {
  final rr = RRect.fromRectAndRadius(Rect.fromLTWH(0.8, 0.8, size.width - 1.6, size.height - 1.6), const Radius.circular(22));
  final box = Offset.zero & size;
  final head = lighter(c);
  final a = SweepGradient(
    colors: <Color>[_al(head, 0), _al(head, 0.95), _al(head, 0), _al(head, 0)],
    stops: const <double>[0.0, 0.07, 0.16, 1.0],
    transform: GradientRotation(t * _tau * 2 + index * 1.3),
  );
  canvas.drawRRect(
    rr,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..shader = a.createShader(box),
  );
  final pale = Color.lerp(c, Colors.white, 0.75) ?? Colors.white;
  final b = SweepGradient(
    colors: <Color>[_al(pale, 0), _al(pale, 0.6), _al(pale, 0), _al(pale, 0)],
    stops: const <double>[0.0, 0.05, 0.11, 1.0],
    transform: GradientRotation(-t * _tau * 3 + index * 2.1 + 3),
  );
  canvas.drawRRect(
    rr,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1
      ..shader = b.createShader(box),
  );
}

class _SatSpec {
  final double r, a, size;
  final int dir, i;
  const _SatSpec(this.r, this.a, this.size, this.dir, this.i);
}

/// Where the orbiting covers are at time t. The first two ride the inner ring, the next two the outer ring.
List<_SatSpec> _satSpecs(int m, int tile, double t) {
  final out = <_SatSpec>[];
  final ta = tile.isEven ? 4 : -5; // whole turns per 120 s; the sign is the direction
  final tb = tile.isEven ? -3 : 3;
  for (var i = 0; i < m && i < 4; i++) {
    if (i < 2) {
      final cnt = math.min(m, 2);
      out.add(_SatSpec(50, t * ta * _tau + i * _tau / cnt - 0.8 + tile * 0.9, 26, ta > 0 ? 1 : -1, i));
    } else {
      final cnt = math.min(m - 2, 2);
      out.add(_SatSpec(74, t * tb * _tau + (i - 2) * _tau / cnt + 1.9 + tile * 0.5, 22, tb > 0 ? 1 : -1, i));
    }
  }
  return out;
}

// ------------------------------------------------------------- tap burst

/// The frame every tile sits in: gradient, border, ripple, clipping, and a burst of light where you touch it.
class _Shell extends StatefulWidget {
  final Color color;
  final Alignment begin;
  final Alignment end;
  final int alpha0;
  final bool still;
  final bool lite;
  final VoidCallback onTap;
  final Widget Function(BuildContext context, BoxConstraints cons) builder;
  const _Shell({
    required this.color,
    required this.begin,
    required this.end,
    required this.alpha0,
    required this.still,
    required this.lite,
    required this.onTap,
    required this.builder,
  });

  @override
  State<_Shell> createState() => _ShellState();
}

class _ShellState extends State<_Shell> with SingleTickerProviderStateMixin {
  late final AnimationController _b = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
  Offset _o = Offset.zero;

  @override
  void dispose() {
    _b.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.color;
    final radius = BorderRadius.circular(22);
    return Material(
      color: Colors.transparent,
      child: Ink(
        decoration: BoxDecoration(
          borderRadius: radius,
          gradient: LinearGradient(begin: widget.begin, end: widget.end, colors: [c.withAlpha(widget.alpha0), Colors.white.withAlpha(8)], stops: const [0, 0.75]),
          border: Border.all(color: Colors.white.withAlpha(23)),
        ),
        child: InkWell(
          borderRadius: radius,
          onTap: widget.onTap,
          onTapDown: (TapDownDetails d) {
            if (widget.still || widget.lite) return;
            _o = d.localPosition;
            _b.forward(from: 0);
          },
          child: ClipRRect(
            borderRadius: radius,
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints cons) => Stack(
                children: [
                  Positioned.fill(child: widget.builder(context, cons)),
                  Positioned.fill(
                    child: IgnorePointer(
                      child: AnimatedBuilder(
                        animation: _b,
                        builder: (BuildContext _, Widget? __) => CustomPaint(painter: _BurstPainter(_b.value, _o, c)),
                      ),
                    ),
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

/// A shock-wave ring, a flash and a ring of sparks from the point you touched.
class _BurstPainter extends CustomPainter {
  final double q;
  final Offset o;
  final Color c;
  _BurstPainter(this.q, this.o, this.c);

  @override
  void paint(Canvas canvas, Size size) {
    if (q <= 0 || q >= 1) return;
    final hi = lighter(c);
    final e = Curves.easeOutCubic.transform(q);
    canvas.drawCircle(o, 70, Paint()..shader = ui.Gradient.radial(o, 70, <Color>[_al(Colors.white, 0.28 * (1 - q)), _al(hi, 0)]));
    canvas.drawCircle(
      o,
      10 + e * 160,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4 * (1 - q) + 0.4
        ..color = _al(hi, (1 - q) * 0.7),
    );
    final q2 = (q - 0.15) / 0.85;
    if (q2 > 0) {
      final e2 = Curves.easeOutCubic.transform(q2);
      canvas.drawCircle(
        o,
        8 + e2 * 120,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = _al(Colors.white, (1 - q2) * 0.4),
      );
    }
    final sp = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.8
      ..color = _al(Colors.white, (1 - q) * 0.9);
    for (var i = 0; i < 14; i++) {
      final a = i * _tau / 14 + 0.3;
      final reach = 40 + 60 * (((i * 37) % 10) / 10);
      final r1 = e * reach * 0.6;
      final r2 = e * reach;
      canvas.drawLine(o + Offset(math.cos(a) * r1, math.sin(a) * r1), o + Offset(math.cos(a) * r2, math.sin(a) * r2), sp);
    }
  }

  @override
  bool shouldRepaint(covariant _BurstPainter old) => old.q != q || old.o != o || old.c != c;
}

// ---------------------------------------------------------------- wide tile

class _Hero extends StatelessWidget {
  final MenuCat cat;
  final String sub;
  final Animation<double> anim;
  final bool playing;
  final bool still;
  final bool lite;
  final VoidCallback onTap;
  const _Hero({required this.cat, required this.sub, required this.anim, required this.playing, required this.still, required this.lite, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = cat.color;
    return SizedBox(
      width: double.infinity,
      height: 92,
      child: _Shell(
        color: c,
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        alpha0: 72,
        still: still,
        lite: lite,
        onTap: onTap,
        builder: (BuildContext context, BoxConstraints cons) => Stack(
          children: [
            Positioned.fill(child: CustomPaint(painter: _HeroSkyPainter(anim: anim, c: c, playing: playing, still: still, lite: lite))),
            Positioned(
              right: 18,
              bottom: 16,
              child: SizedBox(
                width: 95,
                height: 44,
                child: AnimatedBuilder(
                  animation: anim,
                  builder: (BuildContext _, Widget? __) => CustomPaint(painter: _BarsPainter(anim.value, playing && !still, lighter(c))),
                ),
              ),
            ),
            Positioned(right: 16, top: 14, child: FaIcon(Fa.chevron_right_rounded, size: 22, color: Colors.white.withAlpha(110))),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(cat.name, style: const TextStyle(fontSize: 19, height: 1.1, fontWeight: FontWeight.w800, letterSpacing: -0.4)),
                  const SizedBox(height: 4),
                  Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: Colors.white.withAlpha(190))),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The sky behind "All Songs": nebula, aurora, constellations, a turning spiral galaxy with a comet, a shooting star and rim lights.
class _HeroSkyPainter extends CustomPainter {
  final Animation<double> anim;
  final Color c;
  final bool playing;
  final bool still;
  final bool lite;
  _HeroSkyPainter({required this.anim, required this.c, required this.playing, required this.still, required this.lite}) : super(repaint: anim);

  @override
  void paint(Canvas canvas, Size size) {
    final t = anim.value;
    final hi = lighter(c);
    final w = size.width, h = size.height;
    final br = 1 + 0.05 * math.sin(t * _tau * 5);
    final nc = Offset(w * 0.86 + math.sin(t * _tau * 4) * 12, h * 0.6 + math.cos(t * _tau * 3) * 6);
    canvas.drawRect(Offset.zero & size, Paint()..shader = ui.Gradient.radial(nc, 190 * br, <Color>[_al(c, 0.42), _al(c, 0)]));
    canvas.drawRect(Offset.zero & size, Paint()..shader = ui.Gradient.radial(Offset(w * 0.05, 0), 120, <Color>[_al(hi, 0.16), _al(hi, 0)]));
    if (!lite) _drawAurora(canvas, size, t, c, 7, amp: 6, band: 22, alpha: 0.22);
    _drawStars(canvas, size, t, _starsFor(0, 44), hi);
    if (lite) return;
    _drawConstellation(canvas, size, t, hi);

    final g = Offset(math.max(w * 0.5, w - 150), h * 0.5);
    canvas.drawCircle(g, 30, Paint()..shader = ui.Gradient.radial(g, 30, <Color>[_al(hi, 0.5), _al(hi, 0)]));
    final pulse = playing && !still;
    if (pulse) {
      for (var k = 0; k < 2; k++) {
        final q = (t * 40 + k * 0.5) % 1.0;
        final rr = 18 + q * 84;
        canvas.drawOval(
          Rect.fromCenter(center: g, width: rr * 2, height: rr * 1.24),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2
            ..color = _al(hi, (1 - q) * 0.3),
        );
      }
    }
    for (var arm = 0; arm < 3; arm++) {
      for (var j = 0; j < 22; j++) {
        final f = 1 - j / 22;
        final r = 5.0 + j * 2.7;
        final a = arm * _tau / 3 + j * 0.30 + t * _tau * 2;
        final p = g + Offset(math.cos(a) * r, math.sin(a) * r * 0.62);
        canvas.drawCircle(p, 0.7 + f * 1.3, Paint()..color = _al(Color.lerp(Colors.white, hi, 0.5) ?? hi, f * 0.8));
      }
    }
    // a comet circling the galaxy
    final ca = t * _tau * 3;
    for (var j = 12; j >= 0; j--) {
      final a2 = ca - j * 0.09;
      final p = g + Offset(math.cos(a2) * 54, math.sin(a2) * 54 * 0.62);
      final f = 1 - j / 13;
      canvas.drawCircle(p, 0.8 + 2.2 * f, Paint()..color = _al(Colors.white, f * 0.85));
    }
    final ch = g + Offset(math.cos(ca) * 54, math.sin(ca) * 54 * 0.62);
    canvas.drawCircle(ch, 9, Paint()..shader = ui.Gradient.radial(ch, 9, <Color>[_al(hi, 0.7), _al(hi, 0)]));

    if (!still) _drawShooting(canvas, size, t, 99);
    _drawGlint(canvas, size, t, 3);
    _drawRim(canvas, size, t, c, 5);
  }

  @override
  bool shouldRepaint(covariant _HeroSkyPainter old) => old.c != c || old.playing != playing || old.still != still || old.lite != lite;
}

/// Fourteen bars that move while a song plays and rest low when nothing does. Sparks rise off them.
class _BarsPainter extends CustomPainter {
  final double t;
  final bool playing;
  final Color color;
  _BarsPainter(this.t, this.playing, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    const n = 14;
    final p = Paint()..color = color.withAlpha(215);
    final sp = Paint();
    for (var i = 0; i < n; i++) {
      final seed = math.sin(i * 12.9898) * 43758.5453;
      final hh = seed - seed.floorToDouble();
      final double h;
      if (playing) {
        final k = 0.5 + 0.5 * math.sin(t * math.pi * 2 * 110 + i * 0.7);
        h = 8 + (14 + hh * 26 - 8) * k;
      } else {
        h = 6 + hh * 8;
      }
      final x = i * 7.0;
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, size.height - h, 4, h), const Radius.circular(2)), p);
      if (playing && i.isEven) {
        final q = (t * 60 + i * 0.37) % 1.0;
        sp.color = _al(Colors.white, (1 - q) * 0.85);
        canvas.drawCircle(Offset(x + 2 + math.sin(q * 6 + i) * 3, size.height - h - 3 - q * 22), 1.3, sp);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _BarsPainter old) => old.t != t || old.playing != playing || old.color != color;
}

// -------------------------------------------------------------- orbit tiles

class _OrbitTile extends StatelessWidget {
  final MenuCat cat;
  final int index;
  final Animation<double> anim;
  final bool playing;
  final bool still;
  final bool lite;
  final List<String> covers;
  final List<String> names;
  final VoidCallback onTap;
  const _OrbitTile({
    required this.cat,
    required this.index,
    required this.anim,
    required this.playing,
    required this.still,
    required this.lite,
    required this.covers,
    required this.names,
    required this.onTap,
  });

  String _sub() {
    final n = cat.count;
    if (n == 0) return cat.name == 'Playlists' ? 'Make your first' : 'Nothing yet';
    return '$n ${_noun(cat.name, n)}';
  }

  static String _noun(String name, int n) {
    final one = n == 1;
    switch (name) {
      case 'Albums':
        return one ? 'album' : 'albums';
      case 'Artists':
      case 'Album Artists':
        return one ? 'artist' : 'artists';
      case 'Playlists':
        return one ? 'playlist' : 'playlists';
      case 'Folders':
        return one ? 'folder' : 'folders';
      case 'Genres':
        return one ? 'genre' : 'genres';
      case 'Years':
        return one ? 'year' : 'years';
      case 'Composers':
        return one ? 'composer' : 'composers';
      case 'Queue':
        return 'in queue';
      default:
        return one ? 'song' : 'songs';
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = cat.color;
    final empty = cat.count == 0;
    final sats = empty ? 0 : (names.isNotEmpty ? names.length : covers.length);
    return _Shell(
      color: c,
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      alpha0: 77,
      still: still,
      lite: lite,
      onTap: onTap,
      builder: (BuildContext context, BoxConstraints cons) {
        final ctr = Offset(cons.maxWidth - 64, cons.maxHeight * 0.52);
        return Stack(
          children: [
            Positioned.fill(
              child: CustomPaint(
                painter: _TileSkyPainter(anim: anim, c: c, index: index, ctr: ctr, sats: sats, playing: playing, still: still, lite: lite),
              ),
            ),
            if (sats > 0)
              Positioned.fill(
                child: AnimatedBuilder(
                  animation: anim,
                  builder: (BuildContext _, Widget? __) => Stack(
                    children: [for (final sp in _satSpecs(sats, index, anim.value)) _face(ctr, sp, c)],
                  ),
                ),
              ),
            Positioned(
              left: ctr.dx - 24,
              top: ctr.dy - 24,
              child: Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Color.lerp(c, const Color(0xFF0A0A12), 0.6),
                  border: Border.all(color: lighter(c).withAlpha(120)),
                  boxShadow: [BoxShadow(color: c.withAlpha(110), blurRadius: 16, spreadRadius: -2)],
                ),
                child: FaIcon(cat.icon, size: 21, color: Colors.white.withAlpha(235)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 15, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(cat.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 19, height: 1.1, fontWeight: FontWeight.w800, letterSpacing: -0.4)),
                  const SizedBox(height: 4),
                  Text(_sub(), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: empty ? lighter(c) : Colors.white.withAlpha(190))),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _face(Offset ctr, _SatSpec sp, Color c) {
    final p = Offset(ctr.dx + math.cos(sp.a) * sp.r, ctr.dy + math.sin(sp.a) * sp.r);
    final Widget face;
    if (names.isNotEmpty) {
      final nm = names[sp.i];
      final hue = (_hash(nm) % 360).toDouble();
      face = Container(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [HSLColor.fromAHSL(1, hue, 0.7, 0.55).toColor(), HSLColor.fromAHSL(1, (hue + 50) % 360, 0.75, 0.28).toColor()],
          ),
          border: Border.all(color: Colors.white.withAlpha(90), width: 1.5),
          boxShadow: [BoxShadow(color: lighter(c).withAlpha(120), blurRadius: 10)],
        ),
        alignment: Alignment.center,
        child: Text(_initials(nm), style: TextStyle(fontSize: sp.size * 0.36, fontWeight: FontWeight.w800, color: Colors.white)),
      );
    } else {
      face = Container(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white.withAlpha(90), width: 1.5),
          boxShadow: [const BoxShadow(color: Colors.black54, blurRadius: 8, offset: Offset(0, 3)), BoxShadow(color: lighter(c).withAlpha(110), blurRadius: 10)],
          image: DecorationImage(image: ResizeImage(FileImage(File(covers[sp.i])), width: 72), fit: BoxFit.cover),
        ),
      );
    }
    // a little light from the top-left and shade on the far side, so each cover reads as a small planet
    final shade = IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            center: const Alignment(-0.45, -0.55),
            radius: 1.0,
            colors: [Colors.white.withAlpha(85), Colors.white.withAlpha(0), Colors.black.withAlpha(120)],
            stops: const [0.0, 0.5, 1.0],
          ),
        ),
      ),
    );
    return Positioned(left: p.dx - sp.size / 2, top: p.dy - sp.size / 2, width: sp.size, height: sp.size, child: Stack(children: [Positioned.fill(child: face), Positioned.fill(child: shade)]));
  }
}

/// Everything behind the orbiting covers: nebula, aurora, stardust, rings, drifting dust, energy beams, comet tails,
/// beat ripples, a shooting star, a glint and two rim lights.
class _TileSkyPainter extends CustomPainter {
  final Animation<double> anim;
  final Color c;
  final int index;
  final Offset ctr;
  final int sats;
  final bool playing;
  final bool still;
  final bool lite;
  _TileSkyPainter({
    required this.anim,
    required this.c,
    required this.index,
    required this.ctr,
    required this.sats,
    required this.playing,
    required this.still,
    required this.lite,
  }) : super(repaint: anim);

  Paint _ring(double o) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1
    ..color = _al(Colors.white, o);

  @override
  void paint(Canvas canvas, Size size) {
    final t = anim.value;
    final hi = lighter(c);
    final br = 1 + 0.06 * math.sin(t * _tau * 6);
    final nc = ctr + Offset(math.sin(t * _tau * 4 + index) * 10, math.cos(t * _tau * 3 + index) * 8);
    canvas.drawRect(Offset.zero & size, Paint()..shader = ui.Gradient.radial(nc, 135 * br, <Color>[_al(c, 0.40), _al(c, 0)]));
    final tl = Offset(size.width * 0.1, size.height * 0.05);
    canvas.drawRect(Offset.zero & size, Paint()..shader = ui.Gradient.radial(tl, 100, <Color>[_al(hi, 0.14), _al(hi, 0)]));
    if (!lite) _drawAurora(canvas, size, t, c, index);
    _drawStars(canvas, size, t, _starsFor(index + 1, 22), hi);

    // dial ticks on the outer ring, turning slowly
    final ticks = Path();
    for (var k = 0; k < 40; k++) {
      final a = t * _tau + k * _tau / 40;
      final r1 = 74.0 - (k % 5 == 0 ? 5 : 3);
      ticks.moveTo(ctr.dx + math.cos(a) * r1, ctr.dy + math.sin(a) * r1);
      ticks.lineTo(ctr.dx + math.cos(a) * 74.0, ctr.dy + math.sin(a) * 74.0);
    }
    canvas.drawPath(ticks, _ring(0.16));
    canvas.drawCircle(ctr, 74, _ring(0.10));
    canvas.drawCircle(ctr, 50, _ring(0.17));
    final dash = _ring(0.12);
    for (var k = 0; k < 28; k++) {
      canvas.drawArc(Rect.fromCircle(center: ctr, radius: 35), k * _tau / 28, _tau / 28 * 0.5, false, dash);
    }

    // dust drifting on two faint rings between and beyond the orbits
    if (!lite) {
      for (var k = 0; k < 16; k++) {
        final inner = k.isEven;
        final turns = (inner ? 6 : 2) + (k % 3 == 0 ? 1 : 0);
        final a = t * _tau * turns * (inner ? 1 : -1) + k * 0.97 + index;
        final p = ctr + Offset(math.cos(a) * (inner ? 62.0 : 88.0), math.sin(a) * (inner ? 62.0 : 88.0));
        final tw = 0.3 + 0.5 * (0.5 + 0.5 * math.sin(t * _tau * 30 + k * 1.7));
        canvas.drawCircle(p, k % 4 == 0 ? 1.6 : 1.0, Paint()..color = _al(hi, tw));
      }
    }

    // a scanner sweeping the inner ring
    final sa = t * _tau * 7;
    final sr = Rect.fromCircle(center: ctr, radius: 50);
    final scan = SweepGradient(startAngle: 0, endAngle: 0.8, colors: <Color>[_al(hi, 0), _al(hi, 0.8)], transform: GradientRotation(sa - 0.8));
    canvas.drawArc(
      sr,
      sa - 0.8,
      0.8,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round
        ..shader = scan.createShader(sr),
    );

    // beams from the core to every cover, comet tails and a glow behind each one
    final specs = _satSpecs(sats, index, t);
    for (final sp in specs) {
      final p = Offset(ctr.dx + math.cos(sp.a) * sp.r, ctr.dy + math.sin(sp.a) * sp.r);
      if (!lite) {
        final from = ctr + Offset(math.cos(sp.a) * 25, math.sin(sp.a) * 25);
        final beat = 0.55 + 0.45 * math.sin(t * _tau * 40 + sp.i * 1.9);
        canvas.drawLine(
          from,
          p,
          Paint()
            ..strokeWidth = 1
            ..shader = ui.Gradient.linear(from, p, <Color>[_al(hi, 0), _al(hi, 0.38 * beat)]),
        );
      }
      final rect = Rect.fromCircle(center: ctr, radius: sp.r);
      const tail = 1.0;
      final start = sp.dir > 0 ? sp.a - tail : sp.a;
      final g = SweepGradient(
        startAngle: 0,
        endAngle: tail,
        colors: sp.dir > 0 ? <Color>[_al(hi, 0), _al(hi, 0.8)] : <Color>[_al(hi, 0.8), _al(hi, 0)],
        transform: GradientRotation(start),
      );
      canvas.drawArc(
        rect,
        start,
        tail,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round
          ..shader = g.createShader(rect),
      );
      canvas.drawCircle(p, sp.size * 0.95, Paint()..shader = ui.Gradient.radial(p, sp.size * 0.95, <Color>[_al(hi, 0.38), _al(hi, 0)]));
    }

    // the core: a glow, two arcs spinning around it, and ripples in time with playback
    final pulse = playing && !still;
    final hb = pulse ? 0.8 + 0.2 * math.sin(t * _tau * 50) : 0.8;
    canvas.drawCircle(ctr, 46, Paint()..shader = ui.Gradient.radial(ctr, 46, <Color>[_al(hi, 0.42 * hb), _al(hi, 0)]));
    final cr = Rect.fromCircle(center: ctr, radius: 31);
    final ca = t * _tau * 9 * (index.isEven ? 1 : -1);
    for (var k = 0; k < 2; k++) {
      final st = ca + k * math.pi;
      final sg = SweepGradient(startAngle: 0, endAngle: 1.3, colors: <Color>[_al(hi, 0), _al(hi, 0.9)], transform: GradientRotation(st));
      canvas.drawArc(
        cr,
        st,
        1.3,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0
          ..strokeCap = StrokeCap.round
          ..shader = sg.createShader(cr),
      );
    }
    if (pulse) {
      for (var k = 0; k < 2; k++) {
        final q = (t * 50 + k * 0.5) % 1.0;
        canvas.drawCircle(
          ctr,
          26 + q * 42,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4
            ..color = _al(hi, (1 - q) * 0.4),
        );
      }
    }

    if (!lite) {
      if (!still) _drawShooting(canvas, size, t, index);
      _drawGlint(canvas, size, t, index);
      _drawRim(canvas, size, t, c, index);
    }
  }

  @override
  bool shouldRepaint(covariant _TileSkyPainter old) =>
      old.c != c || old.ctr != ctr || old.sats != sats || old.playing != playing || old.still != still || old.lite != lite || old.index != index;
}

int _hash(String s) {
  var h = 7;
  for (final u in s.codeUnits) {
    h = (h * 31 + u) & 0x7fffffff;
  }
  return h;
}

String _initials(String n) {
  final p = n.split(RegExp(r'\s+')).where((String x) => x.isNotEmpty).take(2).toList();
  if (p.isEmpty) return '?';
  return p.map((String x) => x.substring(0, 1).toUpperCase()).join();
}
