import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../app_state.dart';
import '../design.dart';
import '../models.dart';
import '../widgets.dart';
import 'library_screen.dart';
import '../fa.dart';

// Library Dial ("Astrolabe"): three rings that filter each other.
//   outer ring  = a lens (All, Hi-Res, New, Top played)
//   middle ring = the artists in that lens
//   inner ring  = that artist's albums
// The album and its songs sit above the dial, where you read. The hub is the playing disc.
// It is an extra way to browse. The normal Library list is untouched.

const double _kTau = math.pi * 2;
const double _kD2R = math.pi / 180;
const List<String> _kLens = <String>['All', 'Hi-Res', 'New', 'Top played'];
const Color _kGold = Color(0xFFFFC857);

int _ci(int v, int a, int b) => v < a ? a : (v > b ? b : v);
double _cd(double v, double a, double b) => v < a ? a : (v > b ? b : v);
Color _al(Color c, double o) => c.withAlpha((_cd(o, 0, 1) * 255).round());

double _wrap(double a) {
  while (a > math.pi) {
    a -= _kTau;
  }
  while (a < -math.pi) {
    a += _kTau;
  }
  return a;
}

int _hash(String s) {
  var h = 7;
  for (final u in s.codeUnits) {
    h = (h * 31 + u) & 0x7fffffff;
  }
  return h;
}

String _plural(int n, String w) => '$n $w${n == 1 ? '' : 's'}';

String _letterOf(String n) {
  if (n.isEmpty) return '#';
  final c = n.substring(0, 1).toUpperCase();
  return (c.compareTo('A') >= 0 && c.compareTo('Z') <= 0) ? c : '#';
}

String _initials(String n) {
  final p = n.split(RegExp(r'\s+')).where((String x) => x.isNotEmpty).take(2).toList();
  if (p.isEmpty) return '?';
  return p.map((String x) => x.substring(0, 1).toUpperCase()).join();
}

Color _hue(String name, double sat, double light, [int shift = 0]) =>
    HSLColor.fromAHSL(1, ((_hash(name) + shift) % 360).toDouble(), sat, light).toColor();

String _artistKey(Track t) {
  final aa = t.albumArtist.trim();
  if (aa.isNotEmpty) return aa;
  final a = t.artist.trim();
  return a.isEmpty ? 'Unknown artist' : a;
}

String _albumKey(Track t) => t.album.trim().isEmpty ? 'Unknown album' : t.album.trim();

String? _firstArt(List<Track> l) {
  for (final t in l) {
    final a = t.art;
    if (a != null && a.isNotEmpty) return a;
  }
  return null;
}

String _firstYear(List<Track> l) {
  for (final t in l) {
    final y = t.year.trim();
    if (y.isNotEmpty) return y;
  }
  return '';
}

// ---------------------------------------------------------------------- data

class _Alb {
  final String title;
  final List<Track> tracks;
  late _Art artist;
  final String? art;
  final String year;
  final bool hiRes;
  final int plays;
  final int newest;

  _Alb(this.title, this.tracks)
      : art = _firstArt(tracks),
        year = _firstYear(tracks),
        hiRes = tracks.any((Track t) => t.hiRes),
        plays = tracks.fold<int>(0, (int a, Track t) => a + t.plays),
        newest = tracks.fold<int>(0, (int a, Track t) => t.modified > a ? t.modified : a);

  String get quality {
    Track? b;
    for (final t in tracks) {
      if (b == null || t.bits > b.bits || (t.bits == b.bits && t.rate > b.rate)) b = t;
    }
    if (b == null || (b.bits <= 0 && b.rate <= 0)) return '';
    final parts = <String>[];
    if (b.bits > 0) parts.add('${b.bits}-bit');
    if (b.rate > 0) {
      final khz = b.rate / 1000;
      parts.add('${khz == khz.roundToDouble() ? khz.toStringAsFixed(0) : khz.toStringAsFixed(1)} kHz');
    }
    return parts.join(' / ');
  }
}

class _Art {
  final String name;
  final List<_Alb> albums = <_Alb>[];
  _Art(this.name);
  int get plays => albums.fold<int>(0, (int a, _Alb x) => a + x.plays);
}

class _Library {
  final List<_Art> artists;
  final List<_Alb> albums;
  final int cutNew;
  _Library._(this.artists, this.albums, this.cutNew);

  factory _Library.from(List<Track> songs) {
    final byArt = <String, Map<String, List<Track>>>{};
    for (final t in songs) {
      byArt.putIfAbsent(_artistKey(t), () => <String, List<Track>>{}).putIfAbsent(_albumKey(t), () => <Track>[]).add(t);
    }
    final arts = <_Art>[];
    final albs = <_Alb>[];
    for (final e in byArt.entries) {
      final art = _Art(e.key);
      for (final ae in e.value.entries) {
        final tr = ae.value..sort((Track a, Track b) => naturalCompare(a.name, b.name));
        final alb = _Alb(ae.key, tr)..artist = art;
        art.albums.add(alb);
        albs.add(alb);
      }
      art.albums.sort((_Alb a, _Alb b) => naturalCompare(a.title, b.title));
      arts.add(art);
    }
    arts.sort((_Art a, _Art b) => naturalCompare(a.name, b.name));
    return _Library._(arts, albs, DateTime.now().millisecondsSinceEpoch - 30 * 86400000);
  }

  bool pass(_Alb a, int lens) {
    switch (lens) {
      case 1:
        return a.hiRes;
      case 2:
        return a.newest >= cutNew;
      case 3:
        return a.plays > 0;
      default:
        return true;
    }
  }

  List<_Alb> albumsFor(_Art a, int lens) {
    final l = a.albums.where((_Alb x) => pass(x, lens)).toList();
    if (lens == 3) l.sort((_Alb x, _Alb y) => y.plays.compareTo(x.plays));
    return l;
  }

  List<_Art> artistsFor(int lens) {
    final l = artists.where((_Art a) => a.albums.any((_Alb x) => pass(x, lens))).toList();
    if (lens == 3) l.sort((_Art x, _Art y) => y.plays.compareTo(x.plays));
    return l;
  }
}

// -------------------------------------------------------------------- images

/// Cover pictures for the painter. They are decoded small, once, the first time a ring needs them.
class _Imgs {
  final VoidCallback onLoad;
  final Map<String, ui.Image> _ok = <String, ui.Image>{};
  final Set<String> _busy = <String>{};
  bool _dead = false;
  _Imgs(this.onLoad);

  ui.Image? pic(String? path, int w) {
    if (path == null || path.isEmpty) return null;
    final k = '$path@$w';
    final hit = _ok[k];
    if (hit != null) return hit;
    if (_busy.add(k)) _load(path, w, k);
    return null;
  }

  Future<void> _load(String path, int w, String k) async {
    try {
      final f = coverFile(path);
      if (f == null) return;
      final bytes = await f.readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes, targetWidth: w);
      final fr = await codec.getNextFrame();
      if (_dead) {
        fr.image.dispose();
        return;
      }
      _ok[k] = fr.image;
      onLoad();
    } catch (_) {
      // a broken picture simply stays a placeholder
    }
  }

  void dispose() {
    _dead = true;
    for (final i in _ok.values) {
      i.dispose();
    }
    _ok.clear();
  }
}

// ---------------------------------------------------------------------- dial

class _Ring {
  final double step; // degrees between two items
  final double r, w; // radius and band width, for a dial 390 wide
  double pos = 0, vel = 0;
  double? tgt;
  bool reset = false;
  int last = 0;
  int n = 0;
  _Ring(this.step, this.r, this.w);

  int get sel => (reset || n == 0) ? 0 : _ci(pos.round(), 0, n - 1);
}

class _Dial {
  _Library lib;
  final void Function(int ring) onNotch;
  final List<_Ring> rings = <_Ring>[_Ring(27, 211, 52), _Ring(21, 151, 50), _Ring(30, 94, 48)];
  int lens = 0;
  _Art? artist;
  _Alb? album;
  List<_Art> artists = <_Art>[];
  List<_Alb> albums = <_Alb>[];
  int drag = -1;
  double flash = 0;
  _Alb? pendingAlbum;
  double K = 1, cx = 195, cy = 260, W = 390, H = 330;

  _Dial(this.lib, this.onNotch) {
    rings[0].n = _kLens.length;
  }

  void layout(double w, double h, double k, double inset) {
    W = w;
    H = h;
    K = k;
    cx = w / 2;
    cy = h - 66 * k - inset;
  }

  void rebuildArtists() {
    artists = lib.artistsFor(lens);
    rings[1].n = artists.length;
  }

  void rebuildAlbums() {
    final a = artist;
    albums = a == null ? <_Alb>[] : lib.albumsFor(a, lens);
    rings[2].n = albums.length;
  }

  void resetRing(int i) {
    final R = rings[i];
    R.reset = true;
    R.pos = 2.4;
    R.vel = 0;
    R.tgt = null;
    R.last = 2;
  }

  /// Start (or reload after the library changed) on the song that is playing, or keep the current place.
  void reload(_Library l, {Track? focus}) {
    lib = l;
    String? an = artist?.name;
    String? bn = album?.title;
    if (focus != null) {
      an = _artistKey(focus);
      bn = _albumKey(focus);
    }
    rebuildArtists();
    var ai = an == null ? -1 : artists.indexWhere((_Art a) => a.name == an);
    if (ai < 0) ai = 0;
    rings[1].pos = ai.toDouble();
    artist = artists.isEmpty ? null : artists[ai];
    rebuildAlbums();
    var bi = bn == null ? -1 : albums.indexWhere((_Alb x) => x.title == bn);
    if (bi < 0) bi = 0;
    rings[2].pos = bi.toDouble();
    album = albums.isEmpty ? null : albums[bi];
    rings[0].pos = lens.toDouble();
    for (final R in rings) {
      R.vel = 0;
      R.tgt = null;
      R.reset = false;
      R.last = R.pos.round();
    }
  }

  bool syncSelection() {
    var changed = false;
    final iL = rings[0].sel;
    if (iL != lens) {
      lens = iL;
      rebuildArtists();
      resetRing(1);
      artist = null;
      changed = true;
    }
    final a = artists.isEmpty ? null : artists[rings[1].sel];
    if (!identical(a, artist)) {
      artist = a;
      rebuildAlbums();
      resetRing(2);
      album = null;
      changed = true;
    }
    final al = albums.isEmpty ? null : albums[rings[2].sel];
    if (!identical(al, album)) {
      album = al;
      changed = true;
    }
    return changed;
  }

  /// One physics step. Returns true when the selected lens, artist or album changed.
  bool step(double dt) {
    for (var i = 0; i < 3; i++) {
      final R = rings[i];
      if (i != drag) {
        // a ring under the finger is moved by the finger; every other ring coasts or settles
        final maxP = math.max(0, R.n - 1).toDouble();
        if (R.vel.abs() > 0.05 && R.tgt == null) {
          R.pos += R.vel * dt;
          R.vel *= math.exp(-3.4 * dt);
          if (R.pos < 0 || R.pos > maxP) R.vel *= math.exp(-14 * dt);
        } else {
          R.vel = 0;
          final tg = R.tgt;
          final target = tg ?? (R.reset ? 0.0 : _cd(R.pos, 0, maxP).roundToDouble());
          R.pos += (target - R.pos) * (1 - math.exp(-12 * dt));
          if ((target - R.pos).abs() < 0.002) {
            R.pos = target;
            R.tgt = null;
          }
        }
      }
      if (R.reset && R.pos.abs() < 0.12) R.reset = false;
      final rd = R.pos.round();
      if (R.reset) {
        R.last = rd;
      } else if (rd != R.last) {
        R.last = rd;
        flash = 1;
        onNotch(i);
      }
    }
    flash *= math.exp(-7 * dt);
    final changed = syncSelection();
    _resolvePending();
    return changed;
  }

  void _resolvePending() {
    final pa = pendingAlbum;
    if (pa == null) return;
    if (!identical(artist, pa.artist) || rings[1].tgt != null || rings[2].reset) return;
    final j = albums.indexOf(pa);
    pendingAlbum = null;
    if (j > 0) spinTo(2, j);
  }

  void spinTo(int i, int idx) {
    final R = rings[i];
    R.vel = 0;
    R.reset = false;
    final dd = idx - R.pos;
    if (dd.abs() > 9) R.pos = idx - (dd < 0 ? -1 : 1) * 7.0; // far away: skip ahead, then ease in
    R.tgt = idx.toDouble();
  }

  void jumpTo(_Art a, _Alb? al) {
    if (lib.albumsFor(a, lens).isEmpty) {
      lens = 0;
      final r0 = rings[0];
      r0.pos = 0;
      r0.vel = 0;
      r0.tgt = null;
      r0.last = 0;
      rebuildArtists();
    }
    final idx = artists.indexOf(a);
    if (idx < 0) return;
    pendingAlbum = al;
    spinTo(1, idx);
  }

  void letterJump(String l) {
    final idx = artists.indexWhere((_Art a) => _letterOf(a.name) == l);
    if (idx >= 0) spinTo(1, idx);
  }

  int ringAt(double r) {
    for (var i = 0; i < 3; i++) {
      if ((r - rings[i].r * K).abs() <= rings[i].w * K / 2 + 2) return i;
    }
    return -1;
  }
}

// ------------------------------------------------------------------- painter

class _DialPainter extends CustomPainter {
  final _AstrolabeScreenState st;
  _DialPainter(this.st, Listenable repaint) : super(repaint: repaint);

  @override
  bool shouldRepaint(covariant _DialPainter oldDelegate) => true;

  TextPainter _tp(String t, double size, Color col) => TextPainter(
        text: TextSpan(text: t, style: TextStyle(fontSize: size, fontWeight: FontWeight.w700, color: col, height: 1.0)),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();

  @override
  void paint(Canvas c, Size size) {
    final d = st._dial;
    final acc = st._accent;
    c.clipRect(Offset.zero & size);
    for (var i = 0; i < 3; i++) {
      _band(c, d, i, acc);
    }
    _needle(c, d, acc);
    for (var i = 0; i < 3; i++) {
      _items(c, d, i, acc);
    }
    _hub(c, d, acc);
  }

  void _band(Canvas c, _Dial d, int i, Color acc) {
    final R = d.rings[i];
    final K = d.K;
    final ctr = Offset(d.cx, d.cy);
    final r = R.r * K, w = R.w * K, stp = R.step * _kD2R;
    c.drawCircle(ctr, r, Paint()..style = PaintingStyle.stroke..strokeWidth = w..color = d.drag == i ? _al(acc, .10) : Colors.white.withAlpha(9));
    final edge = Paint()..style = PaintingStyle.stroke..strokeWidth = 1..color = Colors.white.withAlpha(26);
    c.drawCircle(ctr, r + w / 2, edge);
    c.drawCircle(ctr, r - w / 2, edge);
    final tp = Path();
    final lo = ((R.pos - 6) * 3).floor(), hi = ((R.pos + 6) * 3).ceil();
    for (var t = lo; t <= hi; t++) {
      final a = -math.pi / 2 + (t / 3 - R.pos) * stp;
      final major = t % 3 == 0;
      final r1 = r + w / 2 - (major ? 9 : 5) * K, r2 = r + w / 2 - 1;
      tp.moveTo(d.cx + math.cos(a) * r1, d.cy + math.sin(a) * r1);
      tp.lineTo(d.cx + math.cos(a) * r2, d.cy + math.sin(a) * r2);
    }
    c.drawPath(tp, Paint()..style = PaintingStyle.stroke..strokeWidth = 1..color = Colors.white.withAlpha(44));
    // the selection window at 12 o'clock
    c.drawArc(
      Rect.fromCircle(center: ctr, radius: r),
      -math.pi / 2 - stp / 2,
      stp,
      false,
      Paint()..style = PaintingStyle.stroke..strokeWidth = w..color = _al(acc, .11 + .2 * d.flash + (d.drag == i ? .08 : 0)),
    );
  }

  void _needle(Canvas c, _Dial d, Color acc) {
    final K = d.K;
    final top = d.cy - 240 * K, bottom = d.cy - 62 * K;
    final lh = lighter(acc);
    for (var y = top; y < bottom; y += 7 * K) {
      final f = (y - top) / (bottom - top);
      c.drawLine(Offset(d.cx, y), Offset(d.cx, math.min(y + 2 * K, bottom)), Paint()..strokeWidth = 1.2..color = _al(lh, .8 * (1 - f)));
    }
    final sz = (5 + 2 * d.flash) * K;
    final tri = Path()
      ..moveTo(d.cx - sz, top - 7 * K)
      ..lineTo(d.cx + sz, top - 7 * K)
      ..lineTo(d.cx, top)
      ..close();
    c.drawPath(tri, Paint()..color = _al(lh, .8 + .2 * d.flash));
  }

  void _items(Canvas c, _Dial d, int i, Color acc) {
    final R = d.rings[i];
    if (R.n == 0) return;
    final r = R.r * d.K, stp = R.step * _kD2R;
    final span = (118 / R.step).ceil() + 1;
    final from = math.max(0, (R.pos - span).floor());
    final to = math.min(R.n - 1, (R.pos + span).ceil());
    for (var k = from; k <= to; k++) {
      final dd = k - R.pos;
      final ad = dd.abs();
      if (ad * R.step > 118) continue;
      final a = -math.pi / 2 + dd * stp;
      final sc = 1 + 0.34 * math.exp(-dd * dd / 0.8);
      final sel = ad < 0.5;
      final op = math.max(0.3, 1 - ad * 0.13);
      final x = d.cx + math.cos(a) * r, y = d.cy + math.sin(a) * r;
      if (i == 0) {
        _lensChip(c, x, y, a, d.K, sc, sel, op, k, acc);
      } else if (i == 1) {
        _avatar(c, x, y, d.K, sc, sel, op, d.artists[k], acc);
      } else {
        _album(c, x, y, d.K, sc, sel, op, d.albums[k], acc);
      }
    }
  }

  void _lensChip(Canvas c, double x, double y, double a, double K, double sc, bool sel, double op, int k, Color acc) {
    final lh = lighter(acc);
    final col = k == 1 ? (sel ? const Color(0xFFFFD88A) : _al(_kGold, .8 * op)) : (sel ? Colors.white : _al(Colors.white, .72 * op));
    final tp = _tp(_kLens[k], 11.5 * K * sc, col);
    final w = tp.width + 20 * K * sc, h = 24 * K * sc;
    c.save();
    c.translate(x, y);
    c.rotate(a + math.pi / 2);
    final rr = RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: w, height: h), Radius.circular(h / 2));
    c.drawRRect(rr, Paint()..color = sel ? _al(acc, .30) : _al(Colors.white, .06 * op));
    c.drawRRect(rr, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.2..color = sel ? _al(lh, .95) : _al(Colors.white, .14 * op));
    tp.paint(c, Offset(-tp.width / 2, -tp.height / 2));
    c.restore();
  }

  void _glow(Canvas c, Offset ctr, double rad, Color acc) {
    c.drawCircle(ctr, rad, Paint()..color = _al(acc, .85)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7));
  }

  void _avatar(Canvas c, double x, double y, double K, double sc, bool sel, double op, _Art a, Color acc) {
    final rad = 17 * K * sc;
    final ctr = Offset(x, y);
    if (sel) _glow(c, ctr, rad, acc);
    final c1 = _hue(a.name, .7, .55), c2 = _hue(a.name, .75, .28, 50);
    c.drawCircle(
      ctr,
      rad,
      Paint()..shader = ui.Gradient.linear(Offset(x - rad, y - rad), Offset(x + rad, y + rad), <Color>[_al(c1, op), _al(c2, op)]),
    );
    c.drawCircle(ctr, rad, Paint()..style = PaintingStyle.stroke..strokeWidth = sel ? 2 : 1..color = sel ? _al(lighter(acc), .95) : _al(Colors.white, .22 * op));
    final tp = _tp(_initials(a.name), 11 * K * sc, _al(Colors.white, op));
    tp.paint(c, Offset(x - tp.width / 2, y - tp.height / 2));
  }

  void _album(Canvas c, double x, double y, double K, double sc, bool sel, double op, _Alb al, Color acc) {
    final rad = 19 * K * sc;
    final ctr = Offset(x, y);
    if (sel) _glow(c, ctr, rad, acc);
    final rect = Rect.fromCircle(center: ctr, radius: rad);
    final img = st._imgs.pic(al.art, 96);
    c.save();
    c.clipPath(Path()..addOval(rect));
    if (img != null) {
      paintImage(canvas: c, rect: rect, image: img, fit: BoxFit.cover, opacity: op, filterQuality: FilterQuality.medium);
    } else {
      final c1 = _hue(al.title, .6, .45), c2 = _hue(al.title, .7, .22, 40);
      c.drawRect(rect, Paint()..shader = ui.Gradient.linear(rect.topLeft, rect.bottomRight, <Color>[_al(c1, op), _al(c2, op)]));
      final tp = _tp(_initials(al.title), 11 * K * sc, _al(Colors.white, .9 * op));
      tp.paint(c, Offset(x - tp.width / 2, y - tp.height / 2));
    }
    c.restore();
    c.drawCircle(ctr, rad, Paint()..style = PaintingStyle.stroke..strokeWidth = sel ? 2 : 1..color = sel ? _al(lighter(acc), .95) : _al(Colors.white, .22 * op));
    if (al.hiRes) c.drawCircle(Offset(x + rad * .72, y - rad * .72), 3.4 * K, Paint()..color = _al(_kGold, op));
  }

  void _hub(Canvas c, _Dial d, Color acc) {
    final s = st.s;
    final K = d.K;
    final ctr = Offset(d.cx, d.cy);
    final h = 56 * K;
    final dur = s.durationMs;
    final prog = dur > 0 ? _cd(s.positionMs.value / dur, 0, 1) : 0.0;
    final ringR = h + 8 * K;
    c.drawCircle(ctr, ringR, Paint()..style = PaintingStyle.stroke..strokeWidth = 4 * K..color = Colors.white.withAlpha(26));
    c.drawArc(
      Rect.fromCircle(center: ctr, radius: ringR),
      -math.pi / 2,
      _kTau * prog,
      false,
      Paint()..style = PaintingStyle.stroke..strokeWidth = 4 * K..strokeCap = StrokeCap.round..color = lighter(acc),
    );
    final ka = -math.pi / 2 + _kTau * prog;
    c.drawCircle(Offset(d.cx + math.cos(ka) * ringR, d.cy + math.sin(ka) * ringR), 3.6 * K, Paint()..color = Colors.white);
    // the disc: the cover of what is playing, turning
    final disc = Rect.fromCircle(center: ctr, radius: h);
    c.save();
    c.clipPath(Path()..addOval(disc));
    c.translate(ctr.dx, ctr.dy);
    c.rotate(st._spin);
    final local = Rect.fromCircle(center: Offset.zero, radius: h);
    final img = st._imgs.pic(s.current?.art, 256);
    if (img != null) {
      paintImage(canvas: c, rect: local, image: img, fit: BoxFit.cover, filterQuality: FilterQuality.medium);
    } else {
      c.drawRect(local, Paint()..shader = ui.Gradient.linear(local.topLeft, local.bottomRight, <Color>[darker(acc, .5), darker(acc, .82)]));
    }
    c.restore();
    c.drawCircle(ctr, h, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.2..color = Colors.white.withAlpha(90));
    c.drawCircle(ctr, 21 * K, Paint()..color = const Color(0x9E07070D));
    final white = Paint()..color = Colors.white;
    if (s.playing) {
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(d.cx - 6 * K, d.cy - 7.5 * K, 4.2 * K, 15 * K), Radius.circular(1.2 * K)), white);
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(d.cx + 1.8 * K, d.cy - 7.5 * K, 4.2 * K, 15 * K), Radius.circular(1.2 * K)), white);
    } else {
      final tri = Path()
        ..moveTo(d.cx - 5 * K, d.cy - 8 * K)
        ..lineTo(d.cx + 8 * K, d.cy)
        ..lineTo(d.cx - 5 * K, d.cy + 8 * K)
        ..close();
      c.drawPath(tri, white);
    }
  }
}

// -------------------------------------------------------------------- screen

class _Pt {
  final bool hub;
  final int ring;
  double a0 = 0, last = 0, moved = 0, r = 0;
  Duration t = Duration.zero;
  _Pt.onHub()
      : hub = true,
        ring = -1;
  _Pt.onRing(this.ring) : hub = false;
}

class AstrolabeScreen extends StatefulWidget {
  final AppState state;
  const AstrolabeScreen({super.key, required this.state});

  @override
  State<AstrolabeScreen> createState() => _AstrolabeScreenState();
}

class _AstrolabeScreenState extends State<AstrolabeScreen> with SingleTickerProviderStateMixin {
  AppState get s => widget.state;
  Color get _accent => accentOf(s);

  late _Library _lib;
  late final _Dial _dial;
  late final _Imgs _imgs;
  late final Ticker _ticker;
  final ValueNotifier<int> _frame = ValueNotifier<int>(0);
  Duration _lastT = Duration.zero;
  double _spin = 0;
  String _sig = '';
  bool _coach = false;
  bool _flagOn = false;
  String _flagL = '', _flagN = '';
  int _lastHaptic = 0;
  _Pt? _pt;
  int _ptId = -1;

  String _signature() => '${s.library.length}|${s.metaRunning}';

  @override
  void initState() {
    super.initState();
    _imgs = _Imgs(() {
      if (mounted) _frame.value++;
    });
    _lib = _Library.from(s.songsSorted);
    _sig = _signature();
    _dial = _Dial(_lib, _onNotch)..reload(_lib, focus: s.current);
    _coach = !(s.sp?.getBool('athana_dial_hint') ?? false);
    _ticker = createTicker(_onFrame)..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _frame.dispose();
    _imgs.dispose();
    super.dispose();
  }

  void _onNotch(int ring) {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastHaptic < 28) return;
    _lastHaptic = now;
    tapFeedback(s);
  }

  void _onFrame(Duration t) {
    final dt = _cd((t - _lastT).inMicroseconds / 1e6, 0, 0.05);
    _lastT = t;
    if (s.playing && !kLook.value.calm) _spin += dt * 0.7;
    final changed = _dial.step(dt);
    final R = _dial.rings[1];
    final tg = R.tgt;
    final on = R.n > 12 && (_dial.drag == 1 || R.vel.abs() > 2.5 || (tg != null && (tg - R.pos).abs() > 3));
    var l = _flagL, n = _flagN;
    if (on && _dial.artists.isNotEmpty) {
      final i = _ci(R.pos.round(), 0, R.n - 1);
      l = _dial.lens == 3 ? '#${i + 1}' : _letterOf(_dial.artists[i].name);
      n = '${i + 1} / ${R.n}';
    }
    if (changed || on != _flagOn || (on && (l != _flagL || n != _flagN))) {
      setState(() {
        _flagOn = on;
        _flagL = l;
        _flagN = n;
      });
    }
    _frame.value++;
  }

  // ---------------------------------------------------------------- pointer
  void _hideCoach() {
    if (!_coach) return;
    setState(() => _coach = false);
    s.sp?.setBool('athana_dial_hint', true);
  }

  void _pd(PointerDownEvent e) {
    if (_pt != null) return;
    _hideCoach();
    final d = _dial;
    final dx = e.localPosition.dx - d.cx, dy = e.localPosition.dy - d.cy;
    final r = math.sqrt(dx * dx + dy * dy);
    _ptId = e.pointer;
    if (r < 70 * d.K) {
      _pt = _Pt.onHub();
      return;
    }
    final i = d.ringAt(r);
    if (i < 0) return;
    final R = d.rings[i];
    R.vel = 0;
    R.tgt = null;
    R.reset = false;
    d.drag = i;
    final a = math.atan2(dy, dx);
    _pt = (_Pt.onRing(i)
      ..a0 = a
      ..last = a
      ..r = r
      ..t = e.timeStamp);
  }

  void _pm(PointerMoveEvent e) {
    final pt = _pt;
    if (pt == null || e.pointer != _ptId || pt.hub) return;
    final d = _dial;
    final R = d.rings[pt.ring];
    final a = math.atan2(e.localPosition.dy - d.cy, e.localPosition.dx - d.cx);
    final da = _wrap(a - pt.last);
    pt.last = a;
    var dp = -da / (R.step * _kD2R);
    if ((R.pos <= 0 && dp < 0) || (R.pos >= R.n - 1 && dp > 0)) dp *= 0.35;
    R.pos += dp;
    pt.moved += da.abs() * pt.r;
    final dt = (e.timeStamp - pt.t).inMicroseconds / 1e6;
    pt.t = e.timeStamp;
    if (dt > 0) R.vel = R.vel * 0.6 + (dp / dt) * 0.4;
  }

  void _end(int id, Offset p, Duration ts, bool ok) {
    final pt = _pt;
    if (pt == null || id != _ptId) return;
    final d = _dial;
    if (pt.hub) {
      final dx = p.dx - d.cx, dy = p.dy - d.cy;
      if (ok && math.sqrt(dx * dx + dy * dy) < 70 * d.K) _hubTap();
    } else {
      final R = d.rings[pt.ring];
      if (ok && pt.moved < 8) {
        final k = R.pos + _wrap(pt.a0 + math.pi / 2) / (R.step * _kD2R);
        R.tgt = _ci(k.round(), 0, math.max(0, R.n - 1)).toDouble();
        R.vel = 0;
      } else if ((ts - pt.t).inMilliseconds > 90) {
        R.vel = 0; // the finger rested before letting go: no fling
      } else {
        R.vel = _cd(R.vel, -14, 14);
      }
    }
    d.drag = -1;
    _pt = null;
  }

  void _hubTap() {
    tapFeedback(s);
    if (s.current == null) {
      final al = _dial.album;
      if (al != null) s.playFrom(al.tracks, 0);
    } else {
      s.togglePlay();
    }
  }

  // ----------------------------------------------------------------- sheets
  void _openSearch() {
    _hideCoach();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF12121A),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (BuildContext ctx) => _SearchSheet(
        lib: _lib,
        onPick: (_Art a, _Alb? al) {
          Navigator.of(ctx).pop();
          setState(() => _dial.jumpTo(a, al));
        },
      ),
    );
  }

  void _openAz() {
    _hideCoach();
    final have = _dial.artists.map((_Art a) => _letterOf(a.name)).toSet();
    final letters = <String>['#', ...'ABCDEFGHIJKLMNOPQRSTUVWXYZ'.split('')];
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF12121A),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (BuildContext ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Jump to a letter', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 2),
              Text('${_plural(_dial.artists.length, 'artist')} in ${_kLens[_dial.lens]}', style: TextStyle(fontSize: 12.5, color: Colors.white.withAlpha(140))),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final l in letters)
                    SizedBox(
                      width: 48,
                      height: 48,
                      child: Material(
                        color: Colors.white.withAlpha(have.contains(l) ? 14 : 5),
                        borderRadius: BorderRadius.circular(14),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: have.contains(l)
                              ? () {
                                  Navigator.of(ctx).pop();
                                  _dial.letterJump(l);
                                }
                              : null,
                          child: Center(
                            child: Text(
                              l,
                              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: have.contains(l) ? Colors.white : Colors.white.withAlpha(60)),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openAlbum(_Alb al) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext _) => TrackListScreen(state: s, title: al.title, source: () => al.tracks),
      ),
    );
  }

  // ------------------------------------------------------------------ build
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: s,
      builder: (BuildContext context, Widget? _) {
        final sig = _signature();
        if (sig != _sig) {
          _sig = sig;
          _lib = _Library.from(s.songsSorted);
          _dial.reload(_lib);
        }
        final accent = _accent;
        return Scaffold(
          backgroundColor: kBg,
          resizeToAvoidBottomInset: false,
          body: Backdrop(
            accent: accent,
            child: SafeArea(
              bottom: false,
              child: Column(
                children: [
                  _topBar(accent),
                  Expanded(child: LayoutBuilder(builder: (BuildContext ctx, BoxConstraints cons) => _body(ctx, cons, accent))),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _body(BuildContext context, BoxConstraints cons, Color accent) {
    final inset = MediaQuery.of(context).padding.bottom;
    final land = cons.maxWidth > cons.maxHeight && cons.maxWidth >= 560;
    final double dw, dh, k;
    if (land) {
      dw = math.min(cons.maxWidth * 0.5, 520.0);
      dh = cons.maxHeight;
      k = _cd(math.min(dw / 390, (dh - inset) / 320), 0.5, 1.4);
    } else {
      dw = cons.maxWidth;
      k = _cd(math.min(cons.maxWidth / 390, (cons.maxHeight * 0.46) / 330), 0.55, 1.4);
      dh = 330 * k + inset;
    }
    _dial.layout(dw, dh, k, inset);
    final readout = Stack(
      children: [
        Positioned.fill(child: _readout(accent)),
        Positioned.fill(
          child: IgnorePointer(
            child: Center(
              child: AnimatedOpacity(
                opacity: _flagOn ? 1 : 0,
                duration: const Duration(milliseconds: 160),
                child: AnimatedScale(
                  scale: _flagOn ? 1 : 0.88,
                  duration: const Duration(milliseconds: 160),
                  child: Container(
                    width: 104,
                    height: 104,
                    decoration: BoxDecoration(
                      color: const Color(0xDB141226),
                      borderRadius: BorderRadius.circular(30),
                      border: Border.all(color: lighter(accent).withAlpha(140)),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(_flagL, style: const TextStyle(fontSize: 44, height: 1.05, fontWeight: FontWeight.w800)),
                        Text(_flagN, style: TextStyle(fontSize: 11, color: Colors.white.withAlpha(140))),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (_coach) Positioned(left: 14, right: 14, bottom: 8, child: _coachCard(accent)),
      ],
    );
    final dial = SizedBox(
      width: dw,
      height: dh,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: _pd,
        onPointerMove: _pm,
        onPointerUp: (PointerUpEvent e) => _end(e.pointer, e.localPosition, e.timeStamp, true),
        onPointerCancel: (PointerCancelEvent e) => _end(e.pointer, e.localPosition, e.timeStamp, false),
        child: RepaintBoundary(child: CustomPaint(size: Size(dw, dh), painter: _DialPainter(this, _frame))),
      ),
    );
    if (land) {
      return Row(children: [Expanded(child: readout), dial]);
    }
    return Column(children: [Expanded(child: readout), dial]);
  }

  Widget _topBar(Color accent) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 14, 2),
      child: Row(
        children: [
          IconButton(icon: const FaIcon(Fa.arrow_back_rounded), tooltip: 'Back', onPressed: () => Navigator.of(context).maybePop()),
          const Expanded(
            child: Text('Library Dial', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, letterSpacing: -0.4)),
          ),
          _pill(Fa.search_rounded, 'Search', _openSearch, true),
          const SizedBox(width: 8),
          _pill(null, 'A–Z', _openAz, _dial.lens != 3),
        ],
      ),
    );
  }

  Widget _pill(FaIconData? icon, String label, VoidCallback onTap, bool enabled) {
    return Opacity(
      opacity: enabled ? 1 : 0.35,
      child: Material(
        color: Colors.white.withAlpha(15),
        shape: StadiumBorder(side: BorderSide(color: Colors.white.withAlpha(26))),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: enabled ? onTap : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[FaIcon(icon, size: 15), const SizedBox(width: 6)],
                Text(label, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, letterSpacing: 0.6)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _coachCard(Color accent) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      decoration: BoxDecoration(
        color: const Color(0xF2181430),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: accent.withAlpha(120)),
        boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 24, offset: Offset(0, 10))],
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Turn a ring, or tap an item on it to jump there. With a long library use Search or A–Z. The normal list is one step back.',
              style: TextStyle(fontSize: 12.5, height: 1.4, color: Colors.white.withAlpha(215)),
            ),
          ),
          const SizedBox(width: 10),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: accent, foregroundColor: Colors.black, shape: const StadiumBorder(), padding: const EdgeInsets.symmetric(horizontal: 14)),
            onPressed: _hideCoach,
            child: const Text('Got it', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
  }

  Widget _readout(Color accent) {
    final d = _dial;
    final al = d.album, ar = d.artist;
    if (al == null || ar == null) {
      final none = s.library.isEmpty;
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 36),
          child: Text(
            none ? 'Add music to your library to use the dial.' : 'Nothing in ${_kLens[d.lens]} yet. Turn the outer ring to change lens.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white.withAlpha(140), height: 1.4),
          ),
        ),
      );
    }
    final cur = s.current;
    final pos = d.artists.indexOf(ar) + 1;
    final label = TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.1, color: Colors.white.withAlpha(140));
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text.rich(
                  TextSpan(
                    style: label,
                    children: [
                      TextSpan(text: _kLens[d.lens].toUpperCase(), style: TextStyle(color: lighter(accent))),
                      const TextSpan(text: '  ›  '),
                      TextSpan(text: ar.name.toUpperCase()),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text('$pos / ${d.artists.length}', style: label),
            ],
          ),
          const SizedBox(height: 10),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 260),
            child: KeyedSubtree(key: ValueKey<_Alb>(al), child: _albumHeader(al, ar, accent)),
          ),
          const SizedBox(height: 6),
          Expanded(
            child: ListView.builder(
              padding: EdgeInsets.zero,
              itemCount: al.tracks.length,
              itemBuilder: (BuildContext c, int i) {
                final t = al.tracks[i];
                final on = cur != null && cur.uri == t.uri;
                return InkWell(
                  onTap: () {
                    tapFeedback(s);
                    s.playFrom(al.tracks, i);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 4),
                    decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Colors.white.withAlpha(12)))),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 26,
                          child: on
                              ? FaIcon(s.playing ? Fa.graphic_eq_rounded : Fa.pause_rounded, size: 16, color: lighter(accent))
                              : Text('${i + 1}', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Colors.white.withAlpha(120))),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            t.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 14, fontWeight: on ? FontWeight.w800 : FontWeight.w500, color: on ? lighter(accent) : Colors.white),
                          ),
                        ),
                        Text(t.durationMs > 0 ? fmtTime(t.durationMs) : '', style: TextStyle(fontSize: 12, color: Colors.white.withAlpha(120))),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _albumHeader(_Alb al, _Art ar, Color accent) {
    final q = al.quality;
    final bits = <Widget>[
      if (al.hiRes) _badge('HI-RES', fill: _kGold, ink: const Color(0xFF1B1300)),
      if (q.isNotEmpty) _badge(q),
    ];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        GestureDetector(
          onTap: () => _openAlbum(al),
          child: Cover(path: al.art, size: 100, radius: 16),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(al.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 21, height: 1.1, fontWeight: FontWeight.w800, letterSpacing: -0.3)),
              const SizedBox(height: 4),
              Text(
                '${ar.name}${al.year.isNotEmpty ? ' · ${al.year}' : ''} · ${_plural(al.tracks.length, 'track')}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, color: Colors.white.withAlpha(140)),
              ),
              if (bits.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(spacing: 6, runSpacing: 6, children: bits),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _badge(String t, {Color? fill, Color ink = Colors.white}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: fill ?? Colors.white.withAlpha(30)),
      ),
      child: Text(t, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 0.6, color: fill == null ? Colors.white.withAlpha(200) : ink)),
    );
  }
}

// ------------------------------------------------------------- search sheet

class _SearchSheet extends StatefulWidget {
  final _Library lib;
  final void Function(_Art artist, _Alb? album) onPick;
  const _SearchSheet({required this.lib, required this.onPick});

  @override
  State<_SearchSheet> createState() => _SearchSheetState();
}

class _SearchSheetState extends State<_SearchSheet> {
  final TextEditingController _q = TextEditingController();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = _q.text.trim().toLowerCase();
    final arts = q.isEmpty ? <_Art>[] : widget.lib.artists.where((_Art a) => a.name.toLowerCase().contains(q)).take(30).toList();
    final albs = q.isEmpty ? <_Alb>[] : widget.lib.albums.where((_Alb a) => a.title.toLowerCase().contains(q)).take(20).toList();
    final mq = MediaQuery.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
      child: SizedBox(
        height: mq.size.height * 0.78,
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(width: 36, height: 4, decoration: BoxDecoration(color: Colors.white.withAlpha(45), borderRadius: BorderRadius.circular(2))),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: TextField(
                controller: _q,
                autofocus: true,
                textInputAction: TextInputAction.search,
                onChanged: (String _) => setState(() {}),
                decoration: InputDecoration(
                  hintText: 'Search artists and albums',
                  prefixIcon: const FaIcon(Fa.search_rounded),
                  filled: true,
                  fillColor: Colors.white.withAlpha(14),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                  contentPadding: const EdgeInsets.symmetric(vertical: 12),
                ),
              ),
            ),
            Expanded(
              child: q.isEmpty
                  ? Center(child: Text('Type a name to jump the dial to it.', style: TextStyle(color: Colors.white.withAlpha(110))))
                  : (arts.isEmpty && albs.isEmpty)
                      ? Center(child: Text('No matches', style: TextStyle(color: Colors.white.withAlpha(110))))
                      : ListView(
                          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                          children: [
                            if (arts.isNotEmpty) _head('ARTISTS'),
                            for (final a in arts)
                              ListTile(
                                leading: CircleAvatar(
                                  backgroundColor: _hue(a.name, .65, .4),
                                  child: Text(_initials(a.name), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Colors.white)),
                                ),
                                title: Text(a.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                                subtitle: Text(_plural(a.albums.length, 'album')),
                                onTap: () => widget.onPick(a, null),
                              ),
                            if (albs.isNotEmpty) _head('ALBUMS'),
                            for (final al in albs)
                              ListTile(
                                leading: Cover(path: al.art, size: 42, radius: 10),
                                title: Text(al.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                                subtitle: Text(al.artist.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                                onTap: () => widget.onPick(al.artist, al),
                              ),
                          ],
                        ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _head(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 4),
        child: Text(t, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1.2, color: Colors.white.withAlpha(120))),
      );
}
