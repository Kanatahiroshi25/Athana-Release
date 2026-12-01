import 'dart:convert';
import 'dart:io';

import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

/// Streaming Drive songs straight from Google instead of downloading them
/// first (stage 1, 2026-11-30).
///
/// How it fits together: the songs in the library were picked through
/// Android's file picker, which only hands out content:// links — and the
/// Drive provider behind those links downloads a file before letting anyone
/// read it (that is why the app keeps offline copies and "warms" the next
/// song). True streaming needs the official door: sign in with Google, get an
/// access token, and let the player read
/// `drive/v3/files/{id}?alt=media`, which honours byte-range requests, so a
/// song starts after its first seconds and seeking jumps straight to the
/// right bytes.
///
/// The file id is found by asking the Drive API for the song's name and
/// matching its size; the answer is cached per song link. Anything that does
/// not resolve falls back to the old download-and-play path, untouched.
///
/// Needs a Google Cloud project with the Drive API enabled and an Android
/// OAuth client for this app's package name and signing SHA-1; without that
/// configuration Google refuses the sign-in and everything simply stays as
/// it was.
class DriveStream {
  static final GoogleSignIn _signIn = GoogleSignIn(scopes: const <String>['https://www.googleapis.com/auth/drive.readonly']);

  static GoogleSignInAccount? account;
  static bool _restoreTried = false;
  static Future<GoogleSignInAccount?>? _restoring;

  static bool get signedIn => account != null;

  /// True while the one silent restore is still running — a moment when
  /// "no token" may only mean "not ready yet", not "signed out".
  static bool get sessionPending => _restoring != null;
  static String get email => account?.email ?? '';

  /// The interactive sign-in (Settings). True when an account was picked.
  static Future<bool> connect() async {
    try {
      account = await _signIn.signIn();
      _restoreTried = true;
      return account != null;
    } catch (_) {
      return false;
    }
  }

  static Future<void> disconnect() async {
    try {
      await _signIn.disconnect();
    } catch (_) {}
    account = null;
    _restoring = null;
  }

  /// The one silent restore, shared by every caller. It used to be guarded
  /// by a flag set BEFORE the sign-in was awaited: a second caller arriving
  /// while the restore was still running (the player and the tag reader ask
  /// at the same moment) saw the flag, skipped the restore and walked away
  /// with "not signed in" — then the song fell back to its content link and
  /// died on the lost permission, seconds before the token arrived.
  static Future<GoogleSignInAccount?> _restore() async {
    try {
      final acc = await _signIn.signInSilently();
      account = acc;
      return acc;
    } catch (_) {
      return null;
    } finally {
      _restoreTried = true;
      _restoring = null;
    }
  }

  /// A currently valid access token, restoring the session silently at most
  /// once. Null when the user has never connected (or was signed out).
  static Future<String?> token() async {
    try {
      var acc = account;
      if (acc == null && !_restoreTried) {
        acc = await (_restoring ??= _restore());
      }
      if (acc == null) return null;
      final auth = await acc.authentication;
      return auth.accessToken;
    } catch (_) {
      return null;
    }
  }

  // ------------------------------------------------------------ file ids

  static const String _cacheKey = 'drive_file_ids_v1';
  static Map<String, String>? _ids;

  static Future<Map<String, String>> _loadIds() async {
    if (_ids != null) return _ids!;
    var out = <String, String>{};
    try {
      final sp = await SharedPreferences.getInstance();
      final raw = sp.getString(_cacheKey);
      if (raw != null && raw.isNotEmpty) {
        final j = jsonDecode(raw);
        if (j is Map) out = j.map((dynamic k, dynamic v) => MapEntry(k.toString(), v.toString()));
      }
    } catch (_) {}
    return _ids = out;
  }

  static Future<void> _saveIds() async {
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString(_cacheKey, jsonEncode(_ids ?? <String, String>{}));
    } catch (_) {}
  }

  /// Every audio file in the connected Drive account: [{id, name, size,
  /// modified}] with modified in epoch milliseconds. Used by Refresh
  /// library to spot songs uploaded to Drive since they were last added —
  /// Drive songs enter the library as picked files, not as a linked folder,
  /// so the folder rescan alone can never see them.
  static Future<List<Map<String, dynamic>>> listAudioFiles(String token) async {
    const exts = {'mp3', 'wav', 'wave', 'flac', 'm4a', 'aac', 'ogg', 'oga', 'opus', 'weba', 'wma', 'aif', 'aiff'};
    final out = <Map<String, dynamic>>[];
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      var page = '';
      for (var guard = 0; guard < 10; guard++) {
        final url = 'https://www.googleapis.com/drive/v3/files?q=${Uri.encodeQueryComponent('trashed = false')}&fields=${Uri.encodeQueryComponent('nextPageToken,files(id,name,size,modifiedTime)')}&pageSize=1000${page.isEmpty ? '' : '&pageToken=$page'}';
        final req = await c.getUrl(Uri.parse(url));
        req.headers.set('Authorization', 'Bearer $token');
        final res = await req.close();
        if (res.statusCode != 200) break;
        final body = await res.transform(utf8.decoder).join();
        final j = jsonDecode(body);
        if (j is! Map) break;
        final files = j['files'];
        if (files is List) {
          for (final f in files.whereType<Map>()) {
            final name = (f['name'] ?? '').toString();
            final dot = name.lastIndexOf('.');
            if (dot < 0 || !exts.contains(name.substring(dot + 1).toLowerCase())) continue;
            final id = (f['id'] ?? '').toString();
            if (id.isEmpty) continue;
            out.add({
              'id': id,
              'name': name,
              'size': int.tryParse((f['size'] ?? '').toString()) ?? 0,
              'modified': DateTime.tryParse((f['modifiedTime'] ?? '').toString())?.millisecondsSinceEpoch ?? 0,
            });
          }
        }
        page = (j['nextPageToken'] ?? '').toString();
        if (page.isEmpty) break;
      }
    } catch (_) {}
    c.close(force: true);
    return out;
  }

  /// The Drive API id of a picked Drive song, matched by name and size.
  /// Cached, so each song is looked up at most once.
  static Future<String?> fileIdFor(Track t, String token) async {
    // A song added by Refresh straight from Drive carries its id in its link.
    if (t.uri.startsWith('drive://file/')) return t.uri.substring('drive://file/'.length);
    final ids = await _loadIds();
    final known = ids[t.uri];
    if (known != null && known.isNotEmpty) return known;
    final escaped = t.name.replaceAll(r'\', r'\\').replaceAll("'", r"\'");
    final query = "name = '$escaped' and trashed = false";
    final url = 'https://www.googleapis.com/drive/v3/files?q=${Uri.encodeQueryComponent(query)}&fields=${Uri.encodeQueryComponent('files(id,name,size)')}&pageSize=10';
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await c.getUrl(Uri.parse(url));
      req.headers.set('Authorization', 'Bearer $token');
      final res = await req.close();
      if (res.statusCode != 200) return null;
      final body = await res.transform(utf8.decoder).join();
      final j = jsonDecode(body);
      if (j is! Map || j['files'] is! List) return null;
      for (final f in (j['files'] as List).whereType<Map>()) {
        final size = int.tryParse((f['size'] ?? '').toString()) ?? -1;
        if (t.size > 0 && size != t.size) continue;
        final id = (f['id'] ?? '').toString();
        if (id.isEmpty) continue;
        ids[t.uri] = id;
        await _saveIds();
        return id;
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      c.close(force: true);
    }
  }
}
