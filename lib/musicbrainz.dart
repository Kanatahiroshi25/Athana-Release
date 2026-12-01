import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;

/// Finds a song's cover and tags on MusicBrainz (the data is public domain) and the Cover Art Archive.
/// It only runs when the person taps "Find cover and tags online". MusicBrainz asks apps to send one request per second at most
/// and to say who they are, so both are done here.

const String _ua = 'AthanaMelody/2.2.0 ( https://github.com/Kanatahiroshi25/Athana-Release )';

/// One possible match.
class MbHit {
  final String title, artist, album, year, release, group;
  final int score, lengthMs;

  /// The MusicBrainz id of the first credited artist, so a match can be
  /// recognised even across scripts (a typed "Yorushika" vs a credited "ヨルシカ").
  final String artistId;
  const MbHit({required this.title, required this.artist, this.album = '', this.year = '', this.release = '', this.group = '', this.score = 0, this.lengthMs = 0, this.artistId = ''});
}

DateTime _lastCall = DateTime.fromMillisecondsSinceEpoch(0);

Future<(int, Uint8List)> _fetch(String url, {int maxBytes = 8 * 1024 * 1024}) {
  Future<(int, Uint8List)> run() async {
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await c.getUrl(Uri.parse(url));
      req.headers.set('User-Agent', _ua);
      req.headers.set('Accept', 'application/json, image/*');
      final res = await req.close();
      final out = BytesBuilder(copy: false);
      await for (final chunk in res) {
        out.add(chunk);
        if (out.length > maxBytes) break;
      }
      return (res.statusCode, out.takeBytes());
    } finally {
      c.close(force: true);
    }
  }

  return run().timeout(const Duration(seconds: 25));
}

/// Waits so that MusicBrainz gets well under one request per second from this phone (they refuse everything above that).
Future<void> _pace() async {
  final wait = 2200 - DateTime.now().difference(_lastCall).inMilliseconds;
  if (wait > 0) await Future<void>.delayed(Duration(milliseconds: wait));
  _lastCall = DateTime.now();
}

String _esc(String s) => s.replaceAll(r'\', r'\\').replaceAll('"', r'\"');

/// "【LIVE】 Song name (2021 Remaster)" -> "Song name"
String cleanForSearch(String s) {
  var t = s.trim();
  t = t.replaceFirst(RegExp(r'^(?:[\[【(][^\]】)]*[\]】)]\s*)+'), '');
  t = t.replaceAll(RegExp(r'\s*[\[(（【][^\])）】]*(?:remaster|remix|live|ver\.?|version|edit|mono|stereo)[^\])）】]*[\])）】]', caseSensitive: false), '');
  t = t.replaceAll(RegExp(r'\s+'), ' ').trim();
  return t.isEmpty ? s.trim() : t;
}

String _credit(dynamic ac) {
  if (ac is! List) return '';
  final b = StringBuffer();
  for (final e in ac) {
    if (e is Map) {
      b.write((e['name'] ?? (e['artist'] is Map ? (e['artist'] as Map)['name'] : '') ?? '').toString());
      b.write((e['joinphrase'] ?? '').toString());
    }
  }
  return b.toString().trim();
}

List<MbHit> _parse(dynamic json) {
  final out = <MbHit>[];
  final seen = <String>{};
  if (json is! Map) return out;
  final recs = json['recordings'];
  if (recs is! List) return out;
  for (final r in recs) {
    if (r is! Map) continue;
    final title = (r['title'] ?? '').toString();
    if (title.isEmpty) continue;
    final artist = _credit(r['artist-credit']);
    var artistId = '';
    final acList = r['artist-credit'];
    if (acList is List && acList.isNotEmpty && acList.first is Map && (acList.first as Map)['artist'] is Map) {
      artistId = ((acList.first as Map)['artist'] as Map)['id']?.toString() ?? '';
    }
    final score = r['score'] is num ? (r['score'] as num).toInt() : 0;
    final len = r['length'] is num ? (r['length'] as num).toInt() : 0;
    final rels = r['releases'] is List ? (r['releases'] as List).whereType<Map>().toList() : <Map>[];
    // Dated releases first, so the year is known.
    rels.sort((Map a, Map b) => ((a['date'] ?? '').toString().isEmpty ? 1 : 0).compareTo((b['date'] ?? '').toString().isEmpty ? 1 : 0));
    if (rels.isEmpty) {
      if (seen.add('$title|$artist|')) out.add(MbHit(title: title, artist: artist, score: score, lengthMs: len, artistId: artistId));
    }
    for (final rel in rels.take(2)) {
      final album = (rel['title'] ?? '').toString();
      if (!seen.add('$title|$artist|$album')) continue;
      final date = (rel['date'] ?? '').toString();
      final year = RegExp(r'^\d{4}').firstMatch(date)?.group(0) ?? '';
      final group = rel['release-group'] is Map ? ((rel['release-group'] as Map)['id'] ?? '').toString() : '';
      out.add(MbHit(title: title, artist: artist, album: album, year: year, release: (rel['id'] ?? '').toString(), group: group, score: score, lengthMs: len, artistId: artistId));
    }
    if (out.length >= 12) break;
  }
  return out;
}

/// Searches already done in this session, so asking again for the same song sends nothing.
final Map<String, List<MbHit>> _cache = <String, List<MbHit>>{};

/// One request. MusicBrainz's servers wobble from time to time (502/503 answers, dropped TLS
/// handshakes, long silences — all seen on 2026-11-30), so a transient failure is retried twice
/// with a growing pause before the search gives up; the total rate still stays far below their
/// one-request-per-second limit. A failure that is not transient becomes a message that says WHY
/// (permission, DNS) — the old text blamed "your internet connection" for all of them.
Future<(int, Uint8List)> _search(String q, {String what = 'recording'}) async {
  final url = 'https://musicbrainz.org/ws/2/$what/?query=${Uri.encodeQueryComponent(q)}&fmt=json&limit=${what == 'recording' ? 10 : 3}';
  await _pace();
  var attemptNo = 0;
  while (true) {
    attemptNo++;
    try {
      final r = await _fetch(url);
      if ((r.$1 == 502 || r.$1 == 503 || r.$1 == 429) && attemptNo < 3) {
        await Future<void>.delayed(Duration(seconds: attemptNo * 4));
        _lastCall = DateTime.now();
        continue;
      }
      return r;
    } on SocketException catch (e) {
      final m = e.message.toLowerCase();
      final transient = m.contains('connection reset') || m.contains('connection timed out') || m.contains('broken pipe') || m.contains('network is unreachable');
      if (transient && attemptNo < 3) {
        await Future<void>.delayed(Duration(seconds: attemptNo * 4));
        _lastCall = DateTime.now();
        continue;
      }
      if (m.contains('permission denied')) {
        throw 'Android refused the connection: this build has no internet permission. Add the INTERNET permission to the main AndroidManifest.xml — debug builds receive it automatically, release builds do not.';
      }
      if (m.contains('failed host lookup') || m.contains('no address associated')) {
        throw 'musicbrainz.org could not be found (a DNS problem). Check the connection, and any Private DNS, VPN or ad-blocker that might be filtering it.';
      }
      throw 'Could not reach MusicBrainz (${e.message}). Check your internet connection.';
    } on HandshakeException {
      if (attemptNo < 3) {
        await Future<void>.delayed(Duration(seconds: attemptNo * 4));
        _lastCall = DateTime.now();
        continue;
      }
      throw 'The secure connection to MusicBrainz failed (TLS handshake). Check the phone\'s date and time, or a VPN / filter that intercepts HTTPS.';
    } on TimeoutException {
      if (attemptNo < 3) {
        await Future<void>.delayed(Duration(seconds: attemptNo * 4));
        _lastCall = DateTime.now();
        continue;
      }
      throw 'MusicBrainz took too long to answer. Check your internet connection, then try again.';
    }
  }
}

/// The MusicBrainz id of an artist, found by name. The English spelling of a Japanese band is usually an alias, so aliases and the
/// sort name count too. Empty when no artist is a clear match.
Future<String> _artistId(String name) async {
  final n = _esc(name);
  final (code, body) = await _search('artist:"$n" OR alias:"$n" OR sortname:"$n"', what: 'artist');
  if (code != 200) {
    debugPrint('[musicbrainz] artist search answered $code');
    return '';
  }
  final j = jsonDecode(utf8.decode(body, allowMalformed: true));
  if (j is! Map || j['artists'] is! List) return '';
  final list = (j['artists'] as List).whereType<Map>().toList();
  for (final a in list) {
    debugPrint('[musicbrainz] artist candidate: ${a['name']} (score ${a['score']})');
  }
  for (final a in list) {
    final score = a['score'] is num ? (a['score'] as num).toInt() : 0;
    if (score >= 75) return (a['id'] ?? '').toString();
    break;
  }
  return '';
}

/// Names worth trying for an artist: as written, without a trailing bracket, and the voice actor of a "(CV. name)" credit.
List<String> _artistNames(String a) {
  final out = <String>[a];
  final base = a.replaceFirst(RegExp(r'\s*[(（\[【][^)）\]】]*[)）\]】]\s*$'), '').trim();
  if (base.isNotEmpty && !out.contains(base)) out.add(base);
  final cv = RegExp(r'[(（]\s*(?:CV|cv|C\.V)[.:：\s]*([^)）]+)[)）]').firstMatch(a);
  final who = cv?.group(1)?.trim() ?? '';
  if (who.isNotEmpty && !out.contains(who)) out.add(who);
  // Several artists written as one text ("A, B & C", "A feat. B", "A x B"): each one on its own.
  final parts = a.split(RegExp(r'\s*(?:,|、|;|&|/|×|\+|\bfeat\.?|\bft\.?|\bfeaturing\b|\bwith\b|\sx\s)\s*', caseSensitive: false));
  for (final raw in parts) {
    final part = raw.trim();
    if (part.isNotEmpty && part != a && !out.contains(part)) out.add(part);
  }
  return out.length > 6 ? out.sublist(0, 6) : out;
}

/// The title as plain words ("WHY?MYSTERY?!ANSWER" -> "WHY MYSTERY ANSWER"), for a looser search.
String _words(String t) => t.replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ').trim();

/// Searches recordings by title and artist. MusicBrainz keeps titles in the song's own language (a Japanese song is listed in
/// Japanese), so when the typed title finds nothing it also looks for the artist's recording with the same length.
/// Throws a short message (String) when the service cannot be reached.
Future<List<MbHit>> mbSearch(String title, String artist, {int durMs = 0}) async {
  final t = cleanForSearch(title);
  final a = cleanForSearch(artist);
  if (t.isEmpty) return const <MbHit>[];
  final key = '${t.toLowerCase()}|${a.toLowerCase()}|${durMs ~/ 1000}';
  final known = _cache[key];
  if (known != null) return known;
  final w = _words(t);
  final names = a.isEmpty ? const <String>[] : _artistNames(a);
  final first = names.isEmpty ? '' : (names.length > 1 ? names[1] : names[0]);
  List<MbHit> run((int, Uint8List) r) {
    if (r.$1 == 502 || r.$1 == 503 || r.$1 == 429) throw 'MusicBrainz is busy right now (it allows about one request a second per internet connection). Wait a minute, then search again.';
    if (r.$1 != 200) throw 'MusicBrainz answered with an error (${r.$1}).';
    return _parse(jsonDecode(utf8.decode(r.$2, allowMalformed: true)));
  }

  bool sameArtist(MbHit h, String id) {
    if (id.isNotEmpty && h.artistId.isNotEmpty) return h.artistId == id;
    final ha = _words(h.artist).toLowerCase();
    if (ha.isEmpty) return false;
    return names.any((String n) {
      final nn = _words(n).toLowerCase();
      return nn.isNotEmpty && (ha.contains(nn) || nn.contains(ha));
    });
  }

  List<MbHit> keep(List<MbHit> hits) {
    _cache[key] = hits;
    return hits;
  }

  // 1) Title AND artist together. MusicBrainz matched both fields (artist
  //    aliases count), so these hits can be trusted as they are.
  if (a.isNotEmpty) {
    final hits = run(await _search('recording:"${_esc(t)}" AND artist:"${_esc(a)}"'));
    if (hits.isNotEmpty) return keep(hits);
    if (w.isNotEmpty && w != t && first.isNotEmpty) {
      final hits = run(await _search('recording:"${_esc(w)}" AND artist:"${_esc(first)}"'));
      if (hits.isNotEmpty) return keep(hits);
    }
  }
  // 2) Inside the artist's own catalogue. A romaji name resolves to the artist
  //    through their aliases ("Yorushika" -> ヨルシカ), whose songs are listed
  //    under Japanese titles a title-only search cannot reach — it used to stop
  //    at an unrelated classical piece whose title is written in romaji
  //    ("Matasaburo" found Symphony Ihatov instead of Yorushika's 又三郎).
  var arid = '';
  if (a.isNotEmpty) {
    for (final n in names) {
      arid = await _artistId(n);
      debugPrint('[musicbrainz] artist "$n" -> ${arid.isEmpty ? 'not found' : arid}');
      if (arid.isNotEmpty) break;
    }
    if (arid.isNotEmpty) {
      if (w.isNotEmpty) {
        final hits = run(await _search('arid:$arid AND recording:"${_esc(w)}"'));
        debugPrint('[musicbrainz] artist catalogue, title "$w" -> ${hits.length} found');
        if (hits.isNotEmpty) return keep(hits);
      }
      if (durMs > 0) {
        final lo = durMs - 8000, hi = durMs + 8000;
        final hits = run(await _search('arid:$arid AND dur:[$lo TO $hi]'));
        debugPrint('[musicbrainz] same artist, length $lo-$hi ms -> ${hits.length} found');
        if (hits.isNotEmpty) {
          // The closest length first, so the right song is on top.
          hits.sort((MbHit x, MbHit y) => (x.lengthMs - durMs).abs().compareTo((y.lengthMs - durMs).abs()));
          return keep(hits);
        }
      }
    }
  }
  // 3) The bare title, as a last resort. When the artist is known, their songs
  //    are picked out of the list (by artist id when there is one, so the
  //    script difference does not matter); the rest is shown only when
  //    nothing of theirs turned up at all.
  for (final q in <String>[
    'recording:"${_esc(t)}"',
    if (w.isNotEmpty && w != t) 'recording:"${_esc(w)}"',
  ]) {
    final hits = run(await _search(q));
    if (hits.isNotEmpty) {
      if (a.isNotEmpty) {
        final mine = hits.where((MbHit h) => sameArtist(h, arid)).toList();
        if (mine.isNotEmpty) {
          mine.sort((MbHit x, MbHit y) => y.score.compareTo(x.score));
          return keep(mine);
        }
      }
      return keep(hits);
    }
  }
  _cache[key] = const <MbHit>[];
  return const <MbHit>[];
}

bool _isImage(Uint8List b) =>
    b.length > 2000 && ((b[0] == 0xFF && b[1] == 0xD8) || (b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47));

/// The front cover of the release, or else of its release group. Null when there is none.
Future<Uint8List?> mbCover(MbHit h) async {
  final urls = <String>[
    if (h.release.isNotEmpty) 'https://coverartarchive.org/release/${h.release}/front-500',
    if (h.group.isNotEmpty) 'https://coverartarchive.org/release-group/${h.group}/front-500',
  ];
  for (final u in urls) {
    try {
      final (code, body) = await _fetch(u);
      if (code == 200 && _isImage(body)) return body;
    } catch (_) {}
  }
  return null;
}
