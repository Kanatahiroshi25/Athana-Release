import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'design.dart';
import 'fa.dart';

// The bottom bar: a floating glass pill with a night sky inside it. The active tab is a glowing capsule that
// glides to the tab you pick, with a little orbit around its icon. Touching the bar sends out a burst of light.
// Everything moves on one slow 120 s clock (whole turns, so no visible jump) and stops in Performance mode
// and when "Reduce animations" is on. Every tab is still a plain labelled tap.

const double _tau = math.pi * 2;
const double _kTabW = 84; // width of one tab, so the whole bar is about 260 wide

/// Total height of this floating nav bar, *excluding* the system bottom inset
/// (the SafeArea inside [OrbitNavBar] adds that inset on top of this):
/// 62 (bar) + 2 (top padding) + 10 (bottom padding) = 74. Shell uses this to
/// reserve scroll room and to dock the mini player above the bar.
/// (Restored with the original design on 2026-11-30 — an ArchiveTune-style
/// full-width bar was tried and the user asked for their own design back.)
const double kOrbitNavBarHeight = 74;

/// The pill's ORIGINAL width: 3 tabs * [_kTabW] + 10 padding. No longer
/// used for layout (all tabs use [navPillWidthFor] since 2026-11-30);
/// kept as the record of the original proportions.
const double kNavPillWidthOriginal = 3 * _kTabW + 10;

/// Width of the floating nav pill for a given screen width, and of the
/// docked mini player above it (shell.dart uses the same function so the
/// two always line up edge to edge).
/// History: the pill used to be a fixed 262 dp (3 tabs * [_kTabW] + 10),
/// which looked cramped; then the mini player was full-width, which looked
/// heavy. The middle ground (user request, 2026-11-30): screen width minus
/// 24 dp of breathing room on each side, capped at 400 dp.
double navPillWidthFor(double screenWidth) {
  final w = screenWidth - 48;
  if (w < 240) return screenWidth < 240 ? screenWidth : 240;
  return w > 400 ? 400 : w;
}

Color _al(Color c, double o) {
  final v = o < 0 ? 0.0 : (o > 1 ? 1.0 : o);
  return c.withAlpha((v * 255).round());
}

Color _shift(Color c, double deg) {
  final h = HSLColor.fromColor(c);
  return h.withHue((h.hue + deg) % 360).toColor();
}

class NavItem {
  final FaIconData icon;
  final FaIconData iconOn;
  final String label;
  final int tab; // the value handed to onTap
  const NavItem(this.icon, this.iconOn, this.label, this.tab);
}

class OrbitNavBar extends StatefulWidget {
  final List<NavItem> items;
  final int index; // the active tab value
  final Color accent;
  final bool playing;
  final int playingTab; // which tab value is "Playing", it ripples while music plays
  final ValueChanged<int> onTap;
  const OrbitNavBar({
    super.key,
    required this.items,
    required this.index,
    required this.accent,
    required this.playing,
    required this.playingTab,
    required this.onTap,
  });

  @override
  State<OrbitNavBar> createState() => _OrbitNavBarState();
}

class _OrbitNavBarState extends State<OrbitNavBar> with TickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 120));
  late final AnimationController _b = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
  Offset _o = Offset.zero;
  int _down = 0;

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
    _b.dispose();
    super.dispose();
  }

  int get _pos {
    final i = widget.items.indexWhere((NavItem e) => e.tab == widget.index);
    return i < 0 ? 0 : i;
  }

  @override
  Widget build(BuildContext context) {
    final accent = widget.accent;
    final l = lighter(accent);
    final n = widget.items.length;
    final pp = widget.items.indexWhere((NavItem e) => e.tab == widget.playingTab);
    return ValueListenableBuilder<Look>(
      valueListenable: kLook,
      builder: (BuildContext context, Look look, Widget? _) {
        final lite = look.lite;
        final still = look.lite || look.calm;
        final Widget body = LayoutBuilder(
          builder: (BuildContext context, BoxConstraints cons) {
            final w = cons.maxWidth;
            final tabW = (w - 10) / n;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (TapDownDetails d) {
                _down = (((d.localPosition.dx - 5) / tabW).floor()).clamp(0, n - 1).toInt();
                if (still) return;
                _o = d.localPosition;
                _b.forward(from: 0);
              },
              onTap: () => widget.onTap(widget.items[_down].tab),
              child: TweenAnimationBuilder<double>(
                tween: Tween<double>(end: _pos.toDouble()),
                duration: const Duration(milliseconds: 420),
                curve: Curves.easeOutBack,
                builder: (BuildContext context, double v, Widget? _) {
                  return SizedBox(
                    height: 62,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: CustomPaint(
                            painter: _NavPainter(anim: _c, v: v, n: n, accent: accent, playing: widget.playing, playPos: pp, still: still, lite: lite),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(5),
                          child: Row(
                            children: [
                              for (var i = 0; i < n; i++)
                                Expanded(
                                  child: _tab(widget.items[i], widget.items[i].tab == widget.index, l),
                                ),
                            ],
                          ),
                        ),
                        Positioned.fill(
                          child: IgnorePointer(
                            child: AnimatedBuilder(
                              animation: _b,
                              builder: (BuildContext _, Widget? __) => CustomPaint(painter: _BurstPainter(_b.value, _o, accent)),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            );
          },
        );

        final decorated = Container(
          decoration: BoxDecoration(
            // Original 85% opacity, restored at the user's request
            // (2026-11-30): the see-through effect they wanted comes from
            // content scrolling behind the bar, not from a thin fill.
            color: lite ? const Color(0xF2101018) : const Color(0xD9101018),
            borderRadius: BorderRadius.circular(30),
            border: Border.all(color: Colors.white.withAlpha(22)),
          ),
          child: body,
        );

        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
            // a compact pill that hugs its three tabs and sits in the middle, not a full-width bar
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints avail) => Center(
                heightFactor: 1,
                child: SizedBox(
                  // Same widened width on EVERY tab (user decision,
                  // 2026-11-30): exactly like the Library menu reference —
                  // screen width minus 24 dp breathing room per side.
                  width: math.min(avail.maxWidth, navPillWidthFor(MediaQuery.of(context).size.width)),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(30),
                      boxShadow: [
                        BoxShadow(color: Colors.black.withAlpha(160), blurRadius: 26, offset: const Offset(0, 10), spreadRadius: -8),
                        if (!lite) BoxShadow(color: accent.withAlpha(46), blurRadius: 30, offset: const Offset(0, 6), spreadRadius: -10),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(30),
                      // Transparent, NOT frosted: the BackdropFilter blur
                      // that used to sit here was removed at the user's
                      // request (2026-11-30) — the pill keeps its translucent
                      // dark colour, but the wallpaper behind it now shows
                      // through sharp instead of blurred.
                      child: decorated,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _tab(NavItem it, bool on, Color l) {
    final dim = Colors.white.withAlpha(135);
    return SizedBox(
      height: 52,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          AnimatedScale(
            scale: on ? 1.1 : 1.0,
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutBack,
            child: FaIcon(on ? it.iconOn : it.icon, size: 22, color: on ? Colors.white : dim),
          ),
          const SizedBox(height: 2.5),
          AnimatedDefaultTextStyle(
            duration: const Duration(milliseconds: 220),
            style: TextStyle(fontSize: 10, fontWeight: on ? FontWeight.w800 : FontWeight.w600, color: on ? l : dim),
            child: Text(it.label),
          ),
        ],
      ),
    );
  }
}

class _Star {
  final double x, y, r, phase;
  final int k;
  const _Star(this.x, this.y, this.r, this.phase, this.k);
}

final List<_Star> _stars = () {
  final r = math.Random(4242);
  return <_Star>[for (var i = 0; i < 30; i++) _Star(r.nextDouble(), r.nextDouble(), 0.5 + r.nextDouble() * 0.9, r.nextDouble() * _tau, 20 + r.nextInt(50))];
}();

/// The whole bar: sky, active capsule, orbit around the active icon, ripples on the Playing tab, light along the edge.
class _NavPainter extends CustomPainter {
  final Animation<double> anim;
  final double v; // slide position in tabs (0..n-1, may overshoot a little)
  final int n;
  final Color accent;
  final bool playing;
  final int playPos;
  final bool still;
  final bool lite;
  _NavPainter({
    required this.anim,
    required this.v,
    required this.n,
    required this.accent,
    required this.playing,
    required this.playPos,
    required this.still,
    required this.lite,
  }) : super(repaint: anim);

  Paint _stroke(Color c, double w) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..color = c;

  @override
  void paint(Canvas canvas, Size size) {
    final t = anim.value;
    final hi = lighter(accent);
    final w = size.width, h = size.height;
    final tabW = (w - 10) / n;
    final pill = Rect.fromLTWH(5 + v * tabW, 5, tabW, h - 10);
    final rr = RRect.fromRectAndRadius(pill, const Radius.circular(24));
    final cx = pill.center.dx;
    const cy = 24.0; // where the active icon sits

    // night sky: a nebula that follows the active tab, a second one far away, and a slow aurora
    final br = 1 + 0.06 * math.sin(t * _tau * 6);
    canvas.drawRect(Offset.zero & size, Paint()..shader = ui.Gradient.radial(Offset(cx, h * 0.5), 120 * br, <Color>[_al(accent, 0.36), _al(accent, 0)]));
    final far = Offset(w - cx, h * 0.2);
    canvas.drawRect(Offset.zero & size, Paint()..shader = ui.Gradient.radial(far, 90, <Color>[_al(_shift(hi, 60), 0.10), _al(_shift(hi, 60), 0)]));
    if (!lite) {
      final col = _shift(hi, 40);
      const steps = 20;
      final ys = <double>[
        for (var s = 0; s <= steps; s++) h * 0.62 + math.sin(s / steps * _tau * 1.6 + t * _tau * 3) * 5 + math.sin(s / steps * _tau * 3.1 - t * _tau * 6) * 2.5,
      ];
      final path = Path()..moveTo(0, ys[0]);
      for (var s = 1; s <= steps; s++) {
        path.lineTo(w * s / steps, ys[s]);
      }
      for (var s = steps; s >= 0; s--) {
        path.lineTo(w * s / steps, ys[s] + 16);
      }
      path.close();
      canvas.drawPath(
        path,
        Paint()..shader = ui.Gradient.linear(Offset(0, h * 0.4), Offset(0, h), <Color>[_al(col, 0), _al(col, 0.16), _al(col, 0)], const <double>[0, 0.5, 1]),
      );
    }
    final starTint = Color.lerp(Colors.white, hi, 0.35) ?? Colors.white;
    for (final s in _stars) {
      final a = 0.16 + 0.5 * (0.5 + 0.5 * math.sin(t * _tau * s.k + s.phase));
      final p = Offset(s.x * w, s.y * h);
      canvas.drawCircle(p, s.r, Paint()..color = _al(starTint, a));
      if (!lite && s.r > 1.1 && a > 0.5) {
        final l = s.r * 3.0;
        final lp = Paint()
          ..strokeWidth = 0.7
          ..color = _al(Colors.white, a * 0.7);
        canvas.drawLine(p - Offset(l, 0), p + Offset(l, 0), lp);
        canvas.drawLine(p - Offset(0, l), p + Offset(0, l), lp);
      }
    }

    // the Playing tab ripples out while music plays
    if (playing && !still && playPos >= 0) {
      final px = 5 + (playPos + 0.5) * tabW;
      for (var k = 0; k < 2; k++) {
        final q = (t * 50 + k * 0.5) % 1.0;
        canvas.drawCircle(Offset(px, cy), 14 + q * 30, _stroke(_al(hi, (1 - q) * 0.3), 1.2));
      }
    }

    // the glowing capsule
    canvas.drawRRect(rr.inflate(4), Paint()..shader = ui.Gradient.radial(pill.center, tabW * 0.9, <Color>[_al(accent, 0.5), _al(accent, 0)]));
    canvas.drawRRect(
      rr,
      Paint()..shader = ui.Gradient.linear(pill.topCenter, pill.bottomCenter, <Color>[_al(accent, 0.55), _al(accent, 0.22)]),
    );
    canvas.save();
    canvas.clipRRect(rr);
    canvas.drawRect(
      Rect.fromLTWH(pill.left, pill.top, pill.width, pill.height * 0.5),
      Paint()..shader = ui.Gradient.linear(pill.topCenter, pill.center, <Color>[_al(Colors.white, 0.22), _al(Colors.white, 0)]),
    );
    // a band of light that passes through the capsule now and then
    final gp = (t * 14) % 1.0;
    if (!lite && gp < 0.2) {
      final q = gp / 0.2;
      final gx = pill.left - 30 + q * (pill.width + 60);
      final path = Path()
        ..moveTo(gx + 20, pill.top)
        ..lineTo(gx + 40, pill.top)
        ..lineTo(gx + 20, pill.bottom)
        ..lineTo(gx, pill.bottom)
        ..close();
      final f = math.sin(q * math.pi);
      canvas.drawPath(path, Paint()..shader = ui.Gradient.linear(Offset(gx, 0), Offset(gx + 40, 0), <Color>[_al(Colors.white, 0), _al(Colors.white, 0.28 * f), _al(Colors.white, 0)], const <double>[0, 0.5, 1]));
    }
    canvas.restore();
    canvas.drawRRect(rr, _stroke(_al(hi, 0.5), 1.1));
    if (!lite) {
      final sg = SweepGradient(
        colors: <Color>[_al(Colors.white, 0), _al(Colors.white, 0.95), _al(Colors.white, 0), _al(Colors.white, 0)],
        stops: const <double>[0, 0.07, 0.16, 1],
        transform: GradientRotation(t * _tau * 3),
      );
      canvas.drawRRect(rr, _stroke(Colors.white, 1.4)..shader = sg.createShader(pill));
    }

    // an orbit around the active icon: ticks, a ring, two comets
    final ctr = Offset(cx, cy);
    final ticks = Path();
    for (var k = 0; k < 24; k++) {
      final a = t * _tau * 2 + k * _tau / 24;
      final r1 = 21.0 - (k % 6 == 0 ? 4 : 2);
      ticks.moveTo(ctr.dx + math.cos(a) * r1, ctr.dy + math.sin(a) * r1);
      ticks.lineTo(ctr.dx + math.cos(a) * 21.0, ctr.dy + math.sin(a) * 21.0);
    }
    canvas.drawPath(ticks, _stroke(_al(Colors.white, 0.28), 1));
    canvas.drawCircle(ctr, 21, _stroke(_al(Colors.white, 0.12), 1));
    for (var k = 0; k < 2; k++) {
      final dir = k == 0 ? 1 : -1;
      final r = k == 0 ? 17.0 : 26.0;
      final turns = k == 0 ? 6 : 4;
      final a = t * _tau * turns * dir + k * 2.4;
      final p = ctr + Offset(math.cos(a) * r, math.sin(a) * r);
      const tail = 0.9;
      final rect = Rect.fromCircle(center: ctr, radius: r);
      final start = dir > 0 ? a - tail : a;
      final g = SweepGradient(
        startAngle: 0,
        endAngle: tail,
        colors: dir > 0 ? <Color>[_al(Colors.white, 0), _al(Colors.white, 0.85)] : <Color>[_al(Colors.white, 0.85), _al(Colors.white, 0)],
        transform: GradientRotation(start),
      );
      canvas.drawArc(rect, start, tail, false, _stroke(Colors.white, 2)..strokeCap = StrokeCap.round..shader = g.createShader(rect));
      canvas.drawCircle(p, 6, Paint()..shader = ui.Gradient.radial(p, 6, <Color>[_al(Colors.white, 0.6), _al(Colors.white, 0)]));
      canvas.drawCircle(p, 1.7, Paint()..color = Colors.white);
    }

    // a shooting star across the bar
    if (!lite && !still) {
      final sp = (t * 12) % 1.0;
      if (sp < 0.12) {
        final q = sp / 0.12;
        const dir = Offset(-0.9, 0.44);
        final head = Offset(w * 0.9, -6) + dir * (q * w * 0.8);
        final tail = head - dir * 46;
        final f = math.sin(q * math.pi);
        canvas.drawLine(tail, head, Paint()
          ..strokeWidth = 1.4
          ..strokeCap = StrokeCap.round
          ..shader = ui.Gradient.linear(tail, head, <Color>[_al(Colors.white, 0), _al(Colors.white, 0.9 * f)]));
        canvas.drawCircle(head, 1.5, Paint()..color = _al(Colors.white, f));
      }
    }

    // light travelling around the edge of the bar
    if (!lite) {
      final edge = RRect.fromRectAndRadius(Rect.fromLTWH(0.8, 0.8, w - 1.6, h - 1.6), const Radius.circular(30));
      final a = SweepGradient(
        colors: <Color>[_al(hi, 0), _al(hi, 0.9), _al(hi, 0), _al(hi, 0)],
        stops: const <double>[0, 0.06, 0.14, 1],
        transform: GradientRotation(t * _tau * 2),
      );
      canvas.drawRRect(edge, _stroke(Colors.white, 1.5)..shader = a.createShader(Offset.zero & size));
    }
  }

  @override
  bool shouldRepaint(covariant _NavPainter old) =>
      old.v != v || old.n != n || old.accent != accent || old.playing != playing || old.playPos != playPos || old.still != still || old.lite != lite;
}

/// A ring of light, a flash and sparks from the point you touched.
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
    canvas.drawCircle(o, 60, Paint()..shader = ui.Gradient.radial(o, 60, <Color>[_al(Colors.white, 0.3 * (1 - q)), _al(hi, 0)]));
    canvas.drawCircle(
      o,
      8 + e * 120,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2 * (1 - q) + 0.4
        ..color = _al(hi, (1 - q) * 0.7),
    );
    final sp = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.7
      ..color = _al(Colors.white, (1 - q) * 0.9);
    for (var i = 0; i < 12; i++) {
      final a = i * _tau / 12 + 0.3;
      final reach = 30 + 40 * (((i * 37) % 10) / 10);
      canvas.drawLine(o + Offset(math.cos(a) * e * reach * 0.6, math.sin(a) * e * reach * 0.6), o + Offset(math.cos(a) * e * reach, math.sin(a) * e * reach), sp);
    }
  }

  @override
  bool shouldRepaint(covariant _BurstPainter old) => old.q != q || old.o != o || old.c != c;
}
