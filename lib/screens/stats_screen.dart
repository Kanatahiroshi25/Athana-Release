import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../app_state.dart';
import '../design.dart';
import '../fa.dart';
import '../models.dart';
import '../stats.dart';
import '../widgets.dart';

/// "Listening stats": plays, listening time and your top songs, artists and albums for the last week,
/// month, year or all time. Everything is counted on the phone from what you play in Athana.
class StatsScreen extends StatefulWidget {
  final AppState state;
  const StatsScreen({super.key, required this.state});

  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _Item {
  final String key;
  String title, sub;
  String? art;
  int plays = 0, ms = 0, bestPlays = 0;
  _Item(this.key, this.title, this.sub);
}

class _Result {
  int plays = 0, ms = 0;
  List<_Item> songs = <_Item>[], artists = <_Item>[], albums = <_Item>[];
  List<int> bars = <int>[];
  List<String> labels = <String>[];
  int peak = 0;
  String peakName = '';
}

class _StatsScreenState extends State<StatsScreen> with SingleTickerProviderStateMixin {
  AppState get s => widget.state;
  int _period = 0; // 0 week, 1 month, 2 year, 3 all time
  bool _more = false;
  late final AnimationController _spin = AnimationController(vsync: this, duration: const Duration(seconds: 48));

  static const List<String> _names = <String>['Week', 'Month', 'Year', 'All time'];
  static const List<String> _mon = <String>['J', 'F', 'M', 'A', 'M', 'J', 'J', 'A', 'S', 'O', 'N', 'D'];
  static const List<String> _monName = <String>['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  static const List<String> _dow = <String>['M', 'T', 'W', 'T', 'F', 'S', 'S'];
  static const List<String> _dowName = <String>['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

  @override
  void initState() {
    super.initState();
    final look = kLook.value;
    if (!look.lite && !look.calm) _spin.repeat();
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  String _dur(int ms) {
    final m = ms ~/ 60000;
    if (m < 60) return '$m min';
    final h = m ~/ 60;
    final r = m % 60;
    return r == 0 ? '$h h' : '$h h $r min';
  }

  String _plural(int n) => n == 1 ? '1 play' : '$n plays';

  /// Several artists in one tag are written with ; between them. Show them with commas.
  String _pretty(String a) => a.replaceAll(RegExp(r'\s*;\s*'), ', ');

  _Result _compute() {
    final res = _Result();
    final now = DateTime.now();
    final today = DateTime.utc(now.year, now.month, now.day);
    final byKey = <String, Track>{for (final Track t in s.library) t.key: t};

    // which plays belong to the chosen period
    final List<ListenEvent> evs;
    if (_period == 3) {
      // all time: the play totals kept on every song, which also cover plays from before the log
      evs = <ListenEvent>[
        for (final Track t in s.library)
          if (t.plays > 0) ListenEvent(t.key, t.title, t.artist, t.album, t.lastPlayed, t.durationMs, t.plays),
      ];
    } else {
      final span = _period == 0 ? 7 : (_period == 1 ? 30 : 365);
      evs = <ListenEvent>[
        for (final ListenEvent e in ListenLog.events)
          if (_daysAgo(today, e.ts) < span) e,
      ];
    }

    final songs = <String, _Item>{};
    final artists = <String, _Item>{};
    final albums = <String, _Item>{};
    for (final ListenEvent e in evs) {
      final t = byKey[e.key];
      final title = t?.title ?? e.title;
      final artist = (t?.artist ?? e.artist).trim();
      final album = (t?.album ?? e.album).trim();
      final art = t?.art;
      final ms = e.ms * e.count;
      res.plays += e.count;
      res.ms += ms;

      final sg = songs.putIfAbsent(e.key, () => _Item(e.key, title, artist.isEmpty ? 'Unknown artist' : artist));
      sg.plays += e.count;
      sg.ms += ms;
      sg.art ??= art;

      final ak = artist.isEmpty ? 'Unknown artist' : artist;
      final ar = artists.putIfAbsent(ak.toLowerCase(), () => _Item(ak.toLowerCase(), ak, ''));
      ar.plays += e.count;
      ar.ms += ms;
      if (e.count > ar.bestPlays || ar.art == null) {
        ar.bestPlays = e.count;
        ar.art = art ?? ar.art;
      }

      final bk = album.isEmpty ? 'Unknown album' : album;
      final bl = albums.putIfAbsent('${bk.toLowerCase()}|${ak.toLowerCase()}', () => _Item(bk.toLowerCase(), bk, ak));
      bl.plays += e.count;
      bl.ms += ms;
      if (e.count > bl.bestPlays || bl.art == null) {
        bl.bestPlays = e.count;
        bl.art = art ?? bl.art;
      }
    }
    int byPlays(_Item a, _Item b) {
      final c = b.plays.compareTo(a.plays);
      return c != 0 ? c : b.ms.compareTo(a.ms);
    }

    res.songs = songs.values.toList()..sort(byPlays);
    res.artists = artists.values.toList()..sort(byPlays);
    res.albums = albums.values.toList()..sort(byPlays);

    // the activity chart is drawn from the log (year and all time show the last twelve months)
    if (_period == 0 || _period == 1) {
      final n = _period == 0 ? 7 : 30;
      final bars = List<int>.filled(n, 0);
      for (final ListenEvent e in ListenLog.events) {
        final d = _daysAgo(today, e.ts);
        if (d >= 0 && d < n) bars[n - 1 - d]++;
      }
      res.bars = bars;
      res.labels = <String>[
        for (var i = 0; i < n; i++)
          if (_period == 0) _dow[today.subtract(Duration(days: n - 1 - i)).weekday - 1] else ((n - 1 - i) % 7 == 0 ? '${today.subtract(Duration(days: n - 1 - i)).day}' : ''),
      ];
      for (var i = 0; i < n; i++) {
        if (bars[i] > res.peak) {
          res.peak = bars[i];
          final day = today.subtract(Duration(days: n - 1 - i));
          res.peakName = _period == 0 ? _dowName[day.weekday - 1].substring(0, 3) : '${_monName[day.month - 1]} ${day.day}';
        }
      }
    } else {
      final bars = List<int>.filled(12, 0);
      for (final ListenEvent e in ListenLog.events) {
        final d = DateTime.fromMillisecondsSinceEpoch(e.ts);
        final back = (now.year - d.year) * 12 + now.month - d.month;
        if (back >= 0 && back < 12) bars[11 - back]++;
      }
      res.bars = bars;
      res.labels = <String>[for (var i = 0; i < 12; i++) _mon[((now.month - 1 - (11 - i)) % 12 + 12) % 12]];
      for (var i = 0; i < 12; i++) {
        if (bars[i] > res.peak) {
          res.peak = bars[i];
          res.peakName = _monName[((now.month - 1 - (11 - i)) % 12 + 12) % 12];
        }
      }
    }
    return res;
  }

  /// How many calendar days before today (0 = today) a moment was.
  int _daysAgo(DateTime today, int ts) {
    final d = DateTime.fromMillisecondsSinceEpoch(ts);
    return today.difference(DateTime.utc(d.year, d.month, d.day)).inDays;
  }

  // ------------------------------------------------------------------ build
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBg,
      body: ListenableBuilder(
        listenable: s,
        builder: (BuildContext context, Widget? _) {
          final accent = accentOf(s);
          final r = _compute();
          return Backdrop(
            accent: accent,
            child: SafeArea(
              child: ListView(
                padding: const EdgeInsets.only(bottom: 44),
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 6, 16, 0),
                    child: Row(children: <Widget>[
                      IconButton(icon: const FaIcon(Fa.arrow_back_rounded), onPressed: () => Navigator.of(context).maybePop()),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
                          const Text('Listening stats', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: -0.5)),
                          Text('Your music, counted on this phone', style: TextStyle(fontSize: 12.5, color: Colors.white.withAlpha(120))),
                        ]),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 12),
                  _periodBar(accent),
                  const SizedBox(height: 14),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 340),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (Widget child, Animation<double> a) => FadeTransition(
                      opacity: a,
                      child: SlideTransition(position: Tween<Offset>(begin: const Offset(0, 0.025), end: Offset.zero).animate(a), child: child),
                    ),
                    layoutBuilder: (Widget? current, List<Widget> previous) => Stack(
                      fit: StackFit.passthrough,
                      alignment: Alignment.topCenter,
                      children: <Widget>[...previous, if (current != null) current],
                    ),
                    child: KeyedSubtree(
                      key: ValueKey<int>(_period),
                      child: r.plays == 0 ? _empty(accent) : _content(r, accent),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _content(_Result r, Color accent) {
    final topN = _more ? 15 : 5;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
      _hero(r, accent),
      const SizedBox(height: 12),
      _insights(r, accent),
      const SizedBox(height: 12),
      _chart(r, accent),
      _head('Top songs', r.songs.length, accent),
      _songSpotlight(r.songs.first, accent),
      for (var i = 1; i < r.songs.length && i < topN; i++) _songRow(i + 1, r.songs[i], r.songs.first.plays, accent),
      if (r.songs.length > 5)
        Center(
          child: TextButton(
            onPressed: () => setState(() => _more = !_more),
            child: Text(_more ? 'Show less' : 'Show more songs'),
          ),
        ),
      _head('Top artists', r.artists.length, accent),
      _artistRail(r.artists, accent),
      _head('Top albums', r.albums.length, accent),
      _albumRail(r.albums, accent),
      Padding(
        padding: const EdgeInsets.fromLTRB(22, 22, 22, 0),
        child: Text(
          _period == 3
              ? 'All time uses the play count kept on every song. Listening time is worked out from the length of the songs you played.'
              : 'Week, month and year count plays from the day this feature arrived. A play is counted after 30 seconds. Listening time is worked out from the length of the songs you played.',
          style: TextStyle(fontSize: 12, height: 1.4, color: Colors.white.withAlpha(105)),
        ),
      ),
    ]);
  }

  // ------------------------------------------------------------ pieces
  BoxDecoration _glass({double radius = 22, Color? tint}) => BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[(tint ?? Colors.white).withAlpha(tint == null ? 22 : 40), Colors.white.withAlpha(7)],
        ),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: Colors.white.withAlpha(26)),
      );

  Widget _periodBar(Color accent) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        decoration: _glass(radius: 18),
        child: LayoutBuilder(builder: (BuildContext context, BoxConstraints box) {
          final w = (box.maxWidth - 8) / _names.length;
          return SizedBox(
            height: 46,
            child: Stack(children: <Widget>[
              AnimatedPositioned(
                duration: const Duration(milliseconds: 280),
                curve: Curves.easeOutCubic,
                left: 4 + _period * w,
                top: 4,
                bottom: 4,
                width: w,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: <Color>[accent.withAlpha(190), accent.withAlpha(95)]),
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: <BoxShadow>[BoxShadow(color: accent.withAlpha(90), blurRadius: 16, spreadRadius: -4)],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(4),
                child: Row(children: <Widget>[
                  for (var i = 0; i < _names.length; i++)
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => setState(() {
                          _period = i;
                          _more = false;
                        }),
                        child: Center(
                          child: AnimatedDefaultTextStyle(
                            duration: const Duration(milliseconds: 200),
                            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: _period == i ? Colors.white : Colors.white.withAlpha(135)),
                            child: Text(_names[i]),
                          ),
                        ),
                      ),
                    ),
                ]),
              ),
            ]),
          );
        }),
      ),
    );
  }

  Widget _empty(Color accent) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
      child: Container(
        padding: const EdgeInsets.fromLTRB(24, 34, 24, 34),
        decoration: _glass(radius: 28),
        child: Column(children: <Widget>[
          SizedBox(
            width: 150,
            height: 150,
            child: Stack(alignment: Alignment.center, children: <Widget>[
              Positioned.fill(child: CustomPaint(painter: _OrbitPainter(accent, 0.15))),
              Container(
                width: 84,
                height: 84,
                decoration: BoxDecoration(shape: BoxShape.circle, color: accent.withAlpha(50), border: Border.all(color: lighter(accent).withAlpha(140), width: 2)),
                child: Center(child: FaIcon(Fa.analytics_rounded, size: 30, color: lighter(accent))),
              ),
            ]),
          ),
          const SizedBox(height: 10),
          const Text('Nothing here yet', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          Text(
            _period == 3 ? 'Play a song for 30 seconds and it shows up here.' : 'Nothing was played in this time. Play a song for 30 seconds and it shows up here.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13.5, height: 1.4, color: Colors.white.withAlpha(140)),
          ),
          const SizedBox(height: 4),
          Text('Your plays stay on this phone.', style: TextStyle(fontSize: 12, color: Colors.white.withAlpha(95))),
        ]),
      ),
    );
  }

  /// The big card: listening time, with the most played song as a record in orbit.
  Widget _hero(_Result r, Color accent) {
    final top = r.songs.first;
    final f = coverFile(top.art);
    final mins = r.ms ~/ 60000;
    final h = mins ~/ 60;
    final m = mins % 60;
    const unit = TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Colors.white70);
    const big = TextStyle(fontSize: 50, fontWeight: FontWeight.w800, height: 1.0, letterSpacing: -1.5);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(30),
        child: Container(
          height: 212,
          decoration: BoxDecoration(border: Border.all(color: Colors.white.withAlpha(30)), borderRadius: BorderRadius.circular(30)),
          child: Stack(fit: StackFit.expand, children: <Widget>[
            if (f != null)
              ImageFiltered(
                imageFilter: ui.ImageFilter.blur(sigmaX: 26, sigmaY: 26),
                child: Transform.scale(scale: 1.5, child: Image.file(f, fit: BoxFit.cover, cacheWidth: 220, gaplessPlayback: true)),
              )
            else
              ColoredBox(color: accent.withAlpha(70)),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: <Color>[kBg.withAlpha(110), kBg.withAlpha(205)],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 20, 12, 18),
              child: Row(children: <Widget>[
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: <Widget>[
                    Text('LISTENING TIME', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 2.4, color: Colors.white.withAlpha(150))),
                    const SizedBox(height: 10),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text.rich(
                        TextSpan(children: <InlineSpan>[
                          if (h > 0) ...<InlineSpan>[TextSpan(text: '$h', style: big), const TextSpan(text: ' h ', style: unit)],
                          TextSpan(text: '$m', style: big),
                          const TextSpan(text: ' min', style: unit),
                        ]),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(children: <Widget>[
                      _pill(Fa.music_note_rounded, '${r.plays} plays', accent),
                      const SizedBox(width: 6),
                      _pill(Fa.library_music_rounded, '${r.songs.length} songs', accent),
                    ]),
                  ]),
                ),
                SizedBox(
                  width: 152,
                  height: 152,
                  child: Stack(alignment: Alignment.center, children: <Widget>[
                    Positioned.fill(
                      child: AnimatedBuilder(
                        animation: _spin,
                        builder: (BuildContext context, Widget? _) => CustomPaint(painter: _OrbitPainter(accent, _spin.value)),
                      ),
                    ),
                    Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: lighter(accent).withAlpha(200), width: 2),
                        boxShadow: <BoxShadow>[BoxShadow(color: accent.withAlpha(120), blurRadius: 26, spreadRadius: -4)],
                      ),
                      child: Cover(path: top.art, size: 96, radius: 48),
                    ),
                  ]),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _pill(FaIconData icon, String text, Color accent) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(color: Colors.white.withAlpha(24), borderRadius: BorderRadius.circular(20), border: Border.all(color: Colors.white.withAlpha(22))),
      child: Row(mainAxisSize: MainAxisSize.min, children: <Widget>[
        FaIcon(icon, size: 11, color: lighter(accent)),
        const SizedBox(width: 5),
        Text(text, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
      ]),
    );
  }

  Widget _insights(_Result r, Color accent) {
    final n = _period == 0 ? 7 : (_period == 1 ? 30 : 12);
    final share = r.plays == 0 ? 0 : (r.artists.first.plays * 100 / r.plays).round();
    Widget tile(FaIconData icon, String value, String label) => Expanded(
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 13, 12, 12),
            decoration: _glass(radius: 20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(color: accent.withAlpha(60), borderRadius: BorderRadius.circular(10)),
                child: Center(child: FaIcon(icon, size: 13, color: lighter(accent))),
              ),
              const SizedBox(height: 10),
              FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(value, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800))),
              const SizedBox(height: 1),
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: Colors.white.withAlpha(130))),
            ]),
          ),
        );
    final String avgV;
    final String avgL;
    if (_period == 3) {
      avgV = '${r.artists.length}';
      avgL = 'Artists';
    } else {
      avgV = (r.plays / n).toStringAsFixed(1);
      avgL = _period == 2 ? 'Plays per month' : 'Plays per day';
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(children: <Widget>[
        tile(Fa.favorite_rounded, r.peak > 0 ? r.peakName : '–', 'Most active'),
        const SizedBox(width: 10),
        tile(Fa.schedule_rounded, avgV, avgL),
        const SizedBox(width: 10),
        tile(Fa.person_outline_rounded, '$share%', 'Top artist share'),
      ]),
    );
  }

  Widget _chart(_Result r, Color accent) {
    if (r.peak == 0) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        decoration: _glass(radius: 24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
          Row(children: <Widget>[
            Expanded(child: Text(_period >= 2 ? 'Activity by month' : 'Activity by day', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800))),
            Text(_period == 3 ? 'last 12 months' : _names[_period].toLowerCase(), style: TextStyle(fontSize: 12, color: Colors.white.withAlpha(115))),
          ]),
          const SizedBox(height: 14),
          TweenAnimationBuilder<double>(
            key: ValueKey<int>(_period),
            tween: Tween<double>(begin: 0, end: 1),
            duration: const Duration(milliseconds: 750),
            curve: Curves.easeOutCubic,
            builder: (BuildContext context, double grow, Widget? _) {
              return SizedBox(
                height: 118,
                child: Stack(children: <Widget>[
                  // faint guide lines
                  for (final double g in const <double>[0.0, 0.5, 1.0]) Positioned(left: 0, right: 0, bottom: 20 + g * 80, child: Container(height: 1, color: Colors.white.withAlpha(g == 0 ? 30 : 14))),
                  Positioned.fill(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: <Widget>[
                        for (var i = 0; i < r.bars.length; i++)
                          Expanded(
                            child: _bar(r.bars[i], r.peak, grow, r.labels[i], r.bars.length > 14, r.bars[i] == r.peak && r.peak > 0, i == r.bars.length - 1, accent),
                          ),
                      ],
                    ),
                  ),
                ]),
              );
            },
          ),
        ]),
      ),
    );
  }

  Widget _bar(int v, int peak, double grow, String label, bool thin, bool isPeak, bool isLast, Color accent) {
    final hgt = v == 0 ? 3.0 : (6 + (v / peak) * 74) * grow;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: thin ? 1.2 : 4),
      child: Column(mainAxisAlignment: MainAxisAlignment.end, children: <Widget>[
        if (isPeak) Padding(padding: const EdgeInsets.only(bottom: 3), child: Text('$v', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: lighter(accent)))),
        Container(
          height: hgt < 3 ? 3 : hgt,
          decoration: BoxDecoration(
            gradient: v == 0
                ? null
                : LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: <Color>[isPeak || isLast ? lighter(accent) : accent, accent.withAlpha(70)]),
            color: v == 0 ? Colors.white.withAlpha(26) : null,
            borderRadius: BorderRadius.vertical(top: const Radius.circular(6), bottom: Radius.circular(thin ? 1 : 3)),
            boxShadow: isPeak ? <BoxShadow>[BoxShadow(color: accent.withAlpha(110), blurRadius: 12, spreadRadius: -2)] : null,
          ),
        ),
        SizedBox(
          height: 20,
          child: OverflowBox(
            minWidth: 0,
            maxWidth: 40,
            child: Center(child: Text(label, maxLines: 1, style: TextStyle(fontSize: 10, fontWeight: isLast ? FontWeight.w800 : FontWeight.w500, color: Colors.white.withAlpha(isLast ? 190 : 115)))),
          ),
        ),
      ]),
    );
  }

  Widget _head(String title, int n, Color accent) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 28, 20, 12),
      child: Row(children: <Widget>[
        Container(width: 4, height: 18, decoration: BoxDecoration(color: lighter(accent), borderRadius: BorderRadius.circular(3), boxShadow: <BoxShadow>[BoxShadow(color: accent.withAlpha(140), blurRadius: 8)])),
        const SizedBox(width: 10),
        Expanded(child: Text(title, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, letterSpacing: -0.3))),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
          decoration: BoxDecoration(color: Colors.white.withAlpha(18), borderRadius: BorderRadius.circular(20)),
          child: Text('$n', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white.withAlpha(150))),
        ),
      ]),
    );
  }

  Widget _rankBadge(int rank, Color accent, {double size = 24}) {
    final first = rank == 1;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: first ? LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: <Color>[lighter(accent), accent]) : null,
        color: first ? null : const Color(0xFF1B1A26),
        border: Border.all(color: first ? Colors.white.withAlpha(120) : Colors.white.withAlpha(40)),
      ),
      child: Text('$rank', style: TextStyle(fontSize: size * 0.48, fontWeight: FontWeight.w800, color: first ? const Color(0xFF08080C) : Colors.white)),
    );
  }

  Widget _songSpotlight(_Item it, Color accent) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: _glass(radius: 24, tint: accent),
        child: Row(children: <Widget>[
          Container(
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), boxShadow: <BoxShadow>[BoxShadow(color: accent.withAlpha(100), blurRadius: 22, spreadRadius: -6, offset: const Offset(0, 8))]),
            child: Cover(path: it.art, size: 88, radius: 18),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(color: accent.withAlpha(80), borderRadius: BorderRadius.circular(8)),
                child: const Text('MOST PLAYED', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, letterSpacing: 1.4)),
              ),
              const SizedBox(height: 7),
              Text(it.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, height: 1.15)),
              const SizedBox(height: 3),
              Text(_pretty(it.sub), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: Colors.white.withAlpha(150))),
              const SizedBox(height: 7),
              Text('${_plural(it.plays)}  ·  ${_dur(it.ms)}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: lighter(accent))),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _songRow(int rank, _Item it, int topPlays, Color accent) {
    final frac = topPlays <= 0 ? 0.0 : (it.plays / topPlays).clamp(0.04, 1.0).toDouble();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Row(children: <Widget>[
        SizedBox(width: 26, child: Center(child: _rankBadge(rank, accent, size: 22))),
        const SizedBox(width: 10),
        Cover(path: it.art, size: 50, radius: 13),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
            Text(it.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text(_pretty(it.sub), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: Colors.white.withAlpha(135))),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: Container(
                height: 4,
                color: Colors.white.withAlpha(16),
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: frac,
                  child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: <Color>[accent, lighter(accent)]))),
                ),
              ),
            ),
          ]),
        ),
        const SizedBox(width: 12),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: <Widget>[
          Text(_plural(it.plays), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: lighter(accent))),
          const SizedBox(height: 2),
          Text(_dur(it.ms), style: TextStyle(fontSize: 11.5, color: Colors.white.withAlpha(110))),
        ]),
      ]),
    );
  }

  Widget _artistRail(List<_Item> list, Color accent) {
    final shown = list.take(12).toList();
    return SizedBox(
      height: 172,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: shown.length,
        separatorBuilder: (BuildContext context, int i) => const SizedBox(width: 14),
        itemBuilder: (BuildContext context, int i) {
          final it = shown[i];
          return SizedBox(
            width: 100,
            child: Column(children: <Widget>[
              Stack(clipBehavior: Clip.none, children: <Widget>[
                Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: i == 0 ? <Color>[lighter(accent), accent] : <Color>[Colors.white.withAlpha(70), Colors.white.withAlpha(14)]),
                    boxShadow: i == 0 ? <BoxShadow>[BoxShadow(color: accent.withAlpha(110), blurRadius: 20, spreadRadius: -4)] : null,
                  ),
                  child: Cover(path: it.art, size: 94, radius: 47),
                ),
                Positioned(right: -2, bottom: -2, child: _rankBadge(i + 1, accent)),
              ]),
              const SizedBox(height: 10),
              Text(_pretty(it.title), maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, height: 1.15)),
              const SizedBox(height: 3),
              Text(_plural(it.plays), style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: lighter(accent))),
            ]),
          );
        },
      ),
    );
  }

  Widget _albumRail(List<_Item> list, Color accent) {
    final shown = list.take(12).toList();
    return SizedBox(
      height: 214,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: shown.length,
        separatorBuilder: (BuildContext context, int i) => const SizedBox(width: 14),
        itemBuilder: (BuildContext context, int i) {
          final it = shown[i];
          return SizedBox(
            width: 148,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
              Stack(children: <Widget>[
                Container(
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), boxShadow: i == 0 ? <BoxShadow>[BoxShadow(color: accent.withAlpha(100), blurRadius: 22, spreadRadius: -6, offset: const Offset(0, 8))] : null),
                  child: Cover(path: it.art, size: 148, radius: 20),
                ),
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20),
                      gradient: LinearGradient(begin: Alignment.center, end: Alignment.bottomCenter, colors: <Color>[Colors.transparent, Colors.black.withAlpha(170)]),
                    ),
                  ),
                ),
                Positioned(left: 8, top: 8, child: _rankBadge(i + 1, accent)),
                Positioned(
                  left: 10,
                  bottom: 9,
                  child: Text(_plural(it.plays), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, shadows: <Shadow>[Shadow(blurRadius: 6, color: Colors.black87)])),
                ),
              ]),
              const SizedBox(height: 9),
              Text(it.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(_pretty(it.sub), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: Colors.white.withAlpha(130))),
            ]),
          );
        },
      ),
    );
  }
}

/// Thin rings around the hero record with three small moons going round.
class _OrbitPainter extends CustomPainter {
  final Color accent;
  final double t;
  _OrbitPainter(this.accent, this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final o = size.center(Offset.zero);
    final base = math.min(size.width, size.height) / 2;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawCircle(o, base - 6, ring..color = Colors.white.withAlpha(46));
    canvas.drawCircle(o, base - 20, ring..color = Colors.white.withAlpha(24));
    const radii = <double>[6, 20, 6];
    for (var i = 0; i < 3; i++) {
      final a = t * 2 * math.pi * (i == 1 ? -1.0 : 1.0) * (i == 2 ? 2 : 1) + i * 2.1;
      final p = o + Offset(math.cos(a), math.sin(a)) * (base - radii[i]);
      canvas.drawCircle(p, 7, Paint()..color = accent.withAlpha(120)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
      canvas.drawCircle(p, i == 0 ? 3.6 : 2.6, Paint()..color = lighter(accent));
    }
  }

  @override
  bool shouldRepaint(_OrbitPainter old) => old.t != t || old.accent != accent;
}
