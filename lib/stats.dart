import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// One counted play: which song, and when. `count` is 1 for logged plays; the "All time" view uses
/// it to stand in for the play totals that were counted before the log existed.
class ListenEvent {
  final String key, title, artist, album;
  final int ts, ms, count;
  const ListenEvent(this.key, this.title, this.artist, this.album, this.ts, this.ms, [this.count = 1]);
}

/// A small, local log of every counted play. It feeds the Listening Stats page (week, month, year).
/// It never leaves the phone. Only the newest [_max] plays are kept.
class ListenLog {
  ListenLog._();

  static const String _k = 'athana_listen_log';
  static const int _max = 6000;
  static final List<ListenEvent> events = <ListenEvent>[];
  static SharedPreferences? _sp;

  static void load(SharedPreferences? sp) {
    _sp = sp;
    events.clear();
    final raw = sp?.getString(_k);
    if (raw == null || raw.isEmpty) return;
    try {
      for (final dynamic e in jsonDecode(raw) as List<dynamic>) {
        final l = e as List<dynamic>;
        events.add(ListenEvent(l[0] as String, l[1] as String, l[2] as String, l[3] as String, (l[4] as num).toInt(), (l[5] as num).toInt()));
      }
    } catch (_) {
      events.clear();
    }
  }

  /// Called when a play is counted. [ms] is the length of the song.
  static void add(String key, String title, String artist, String album, int ms) {
    events.add(ListenEvent(key, title, artist, album, DateTime.now().millisecondsSinceEpoch, ms));
    if (events.length > _max) events.removeRange(0, events.length - _max);
    _save();
  }

  static void clear() {
    events.clear();
    _save();
  }

  static void _save() {
    try {
      _sp?.setString(_k, jsonEncode(<List<Object>>[for (final ListenEvent e in events) <Object>[e.key, e.title, e.artist, e.album, e.ts, e.ms]]));
    } catch (_) {}
  }
}
