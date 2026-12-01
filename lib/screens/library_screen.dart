import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../app_state.dart';
import '../design.dart';
import '../edit_dialog.dart';
import '../models.dart';
import '../widgets.dart';
import 'library_menu.dart';
import 'queue_screen.dart';
import 'stats_screen.dart';
import '../fa.dart';

typedef _TrackList = List<Track>;

Map<String, _TrackList> groupTracks(List<Track> songs, String Function(Track) by, String fallback) {
  final m = <String, _TrackList>{};
  for (final t in songs) {
    final raw = by(t).trim();
    m.putIfAbsent(raw.isEmpty ? fallback : raw, () => <Track>[]).add(t);
  }
  final keys = m.keys.toList()..sort(naturalCompare);
  return {for (final k in keys) k: m[k]!};
}

String _dur(int ms) {
  final m = (ms / 60000).round();
  return m >= 60 ? '${m ~/ 60}h ${m % 60}m' : '$m min';
}

String _trackTime(int ms) {
  if (ms <= 0) return '--:--';
  final totalSec = (ms / 1000).round();
  final min = (totalSec ~/ 60).toString().padLeft(2, '0');
  final sec = (totalSec % 60).toString().padLeft(2, '0');
  return '$min:$sec';
}

const List<String> _kDefaultPinnedCats = <String>[
  'All Songs',
  'Playlists',
  'Albums',
  'Artists',
  'Folders',
  'Genres',
];

class LibraryScreen extends StatefulWidget {
  final AppState state;
  const LibraryScreen({super.key, required this.state});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  AppState get s => widget.state;

  bool _classicLargeGrid = false;

  List<String> get _pinnedNames {
    final saved = s.sp?.getStringList('athana_pinned_cats');
    if (saved != null && saved.isNotEmpty) return saved;
    return List<String>.of(_kDefaultPinnedCats);
  }

  Future<void> _savePinnedNames(List<String> names) async {
    await s.sp?.setStringList('athana_pinned_cats', names);
    if (mounted) setState(() {});
  }

  void _open(BuildContext context, Widget page) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (BuildContext _) => page));
  }

  void _showSettingsAndLibrarySheet(BuildContext context, Color accent) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF12121A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (BuildContext ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white.withAlpha(45),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 12),
                ListTile(
                  leading: FaIcon(Fa.settings_rounded, color: lighter(accent)),
                  title: const Text('App Settings & Preferences', style: TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: const Text('Audio output, themes, lyrics, and offline storage'),
                  trailing: const FaIcon(Fa.chevron_right_rounded),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    kTab.value = 3;
                  },
                ),
                ListTile(
                  leading: FaIcon(Fa.equalizer_rounded, color: lighter(accent)),
                  title: const Text('10-Band Parametric Equalizer', style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(s.prefs.eqOn ? 'Active · ${s.prefs.eqPreset}' : 'Tap to configure EQ & Preamp'),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _showQuickEqSheet(context, accent);
                  },
                ),
                ListTile(
                  leading: FaIcon(Fa.analytics_rounded, color: lighter(accent)),
                  title: const Text('Listening Stats', style: TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text(s.library.any((Track t) => t.plays > 0) ? 'Top songs, artists and albums, by week, month or year' : 'Your plays, listening time and favourites'),
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _open(context, StatsScreen(state: s));
                  },
                ),
                const Divider(height: 12, color: Colors.white12),
                ListTile(
                  leading: const FaIcon(Fa.create_new_folder_outlined),
                  title: const Text('Link Music Folder'),
                  onTap: () async {
                    Navigator.of(ctx).pop();
                    toast(context, await s.addFolder());
                  },
                ),
                ListTile(
                  leading: const FaIcon(Fa.add_to_drive_rounded),
                  title: const Text('Add from Google Drive'),
                  onTap: () async {
                    Navigator.of(ctx).pop();
                    await addFromDrive(context, s);
                  },
                ),
                if (s.library.any((Track t) => t.cloud))
                  ListTile(
                    leading: const FaIcon(Fa.cloud_sync_outlined),
                    title: const Text('Sync Drive Folder'),
                    onTap: () async {
                      Navigator.of(ctx).pop();
                      await addFromDrive(context, s, sync: true);
                    },
                  ),
                ListTile(
                  leading: const FaIcon(Fa.audio_file_outlined),
                  title: const Text('Pick Audio Files'),
                  onTap: () async {
                    Navigator.of(ctx).pop();
                    toast(context, await s.addFiles());
                  },
                ),
                if (s.folders.isNotEmpty)
                  ListTile(
                    leading: const FaIcon(Fa.refresh_rounded),
                    title: const Text('Refresh Library'),
                    onTap: () async {
                      Navigator.of(ctx).pop();
                      toast(context, await s.refreshLibrary());
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showCustomizeGridSheet(BuildContext context, List<_Cat> allCats, Color accent) {
    final currentPinned = List<String>.of(_pinnedNames);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF12121A),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (BuildContext ctx) {
        return StatefulBuilder(
          builder: (BuildContext ctx, StateSetter setSheetState) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.white.withAlpha(45),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Customize 6 Pinned Tiles',
                              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Select up to 6 categories for your 2x3 grid (${currentPinned.length}/6)',
                              style: TextStyle(fontSize: 12, color: Colors.white.withAlpha(140)),
                            ),
                          ],
                        ),
                        TextButton(
                          onPressed: () {
                            setSheetState(() {
                              currentPinned
                                ..clear()
                                ..addAll(_kDefaultPinnedCats);
                            });
                            _savePinnedNames(currentPinned);
                          },
                          child: Text('Reset', style: TextStyle(color: lighter(accent), fontWeight: FontWeight.w700)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.48),
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: allCats.length,
                        separatorBuilder: (BuildContext _, int __) => const SizedBox(height: 6),
                        itemBuilder: (BuildContext _, int i) {
                          final cat = allCats[i];
                          final isPinned = currentPinned.contains(cat.name);
                          return Material(
                            color: Colors.transparent,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(14),
                              onTap: () {
                                setSheetState(() {
                                  if (isPinned) {
                                    if (currentPinned.length > 2) currentPinned.remove(cat.name);
                                  } else {
                                    if (currentPinned.length < 6) {
                                      currentPinned.add(cat.name);
                                    } else {
                                      currentPinned.removeLast();
                                      currentPinned.add(cat.name);
                                    }
                                  }
                                });
                                _savePinnedNames(currentPinned);
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                decoration: BoxDecoration(
                                  color: isPinned ? accent.withAlpha(28) : const Color(0xFF181824),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: isPinned ? accent.withAlpha(140) : Colors.white.withAlpha(18),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 32,
                                      height: 32,
                                      decoration: BoxDecoration(
                                        color: cat.color.withAlpha(38),
                                        borderRadius: BorderRadius.circular(9),
                                      ),
                                      child: FaIcon(cat.icon, size: 17, color: cat.color),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        cat.name,
                                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                                      ),
                                    ),
                                    Text(
                                      '${cat.count}',
                                      style: TextStyle(fontSize: 12.5, color: Colors.white.withAlpha(130), fontWeight: FontWeight.w600),
                                    ),
                                    const SizedBox(width: 10),
                                    FaIcon(
                                      isPinned ? Fa.check_circle_rounded : Fa.circle_outlined,
                                      size: 20,
                                      color: isPinned ? accent : Colors.white.withAlpha(60),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.white,
                              side: BorderSide(color: Colors.white.withAlpha(35)),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                            ),
                            onPressed: () {
                              setState(() => _classicLargeGrid = !_classicLargeGrid);
                              Navigator.of(ctx).pop();
                            },
                            icon: FaIcon(_classicLargeGrid ? Fa.grid_view_rounded : Fa.view_agenda_rounded, size: 18),
                            label: Text(_classicLargeGrid ? 'Switch to 2x3 Hybrid' : 'Switch to Classic Cards'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: accent,
                              foregroundColor: const Color(0xFF08080C),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                            ),
                            onPressed: () => Navigator.of(ctx).pop(),
                            child: const Text('Done', style: TextStyle(fontWeight: FontWeight.w800)),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showQuickEqSheet(BuildContext context, Color accent) {
    const bandLabels = <String>['31', '62', '125', '250', '500', '1k', '2k', '4k', '8k', '16k'];
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF101018),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (BuildContext ctx) {
        return ListenableBuilder(
          listenable: s,
          builder: (BuildContext _, Widget? __) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 38,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.white.withAlpha(45),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: accent.withAlpha(32),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: FaIcon(Fa.equalizer_rounded, color: accent, size: 20),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Parametric DSP & 10-Band EQ',
                                style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800),
                              ),
                              Text(
                                s.outLabel.isEmpty ? 'Preset: ${s.prefs.eqPreset}' : '${s.outLabel} · ${s.prefs.eqPreset}',
                                style: TextStyle(fontSize: 12, color: Colors.white.withAlpha(140)),
                              ),
                            ],
                          ),
                        ),
                        TextButton(
                          onPressed: () => s.eqReset(),
                          child: Text('Flat', style: TextStyle(color: Colors.white.withAlpha(170), fontSize: 12.5)),
                        ),
                        Switch(
                          value: s.prefs.eqOn,
                          activeThumbColor: accent,
                          onChanged: (bool v) => s.eqSetOn(v),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Text('Preamp', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white.withAlpha(160))),
                        Expanded(
                          child: SliderTheme(
                            data: SliderTheme.of(ctx).copyWith(
                              activeTrackColor: accent,
                              thumbColor: Colors.white,
                              overlayColor: accent.withAlpha(35),
                              trackHeight: 3,
                            ),
                            child: Slider(
                              value: s.prefs.eqPre.clamp(-12.0, 12.0),
                              min: -12.0,
                              max: 12.0,
                              onChanged: (double v) => s.eqSetPre(v, save: false),
                              onChangeEnd: (double v) => s.eqSetPre(v, save: true),
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 52,
                          child: Text(
                            '${s.prefs.eqPre >= 0 ? '+' : ''}${s.prefs.eqPre.toStringAsFixed(1)} dB',
                            textAlign: TextAlign.right,
                            style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 185,
                      child: Row(
                        children: [
                          for (var i = 0; i < 10; i++)
                            Expanded(
                              child: Column(
                                children: [
                                  Text(
                                    '${s.prefs.eqGains[i] >= 0 ? '+' : ''}${s.prefs.eqGains[i].round()}',
                                    style: TextStyle(fontSize: 9.5, color: Colors.white.withAlpha(140), fontWeight: FontWeight.w700),
                                  ),
                                  Expanded(
                                    child: RotatedBox(
                                      quarterTurns: 3,
                                      child: SliderTheme(
                                        data: SliderTheme.of(ctx).copyWith(
                                          activeTrackColor: s.prefs.eqOn ? accent : Colors.white.withAlpha(70),
                                          inactiveTrackColor: Colors.white.withAlpha(24),
                                          thumbColor: Colors.white,
                                          trackHeight: 3.5,
                                          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                                          overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                                        ),
                                        child: Slider(
                                          value: s.prefs.eqGains[i].clamp(-12.0, 12.0),
                                          min: -12.0,
                                          max: 12.0,
                                          onChanged: (double v) => s.eqSetBand(i, v, save: false),
                                          onChangeEnd: (double v) => s.eqSetBand(i, v, save: true),
                                        ),
                                      ),
                                    ),
                                  ),
                                  Text(
                                    bandLabels[i],
                                    style: TextStyle(fontSize: 10, color: Colors.white.withAlpha(140), fontWeight: FontWeight.w600),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: s,
      builder: (BuildContext context, Widget? _) {
        final accent = accentOf(s);
        final songs = s.songsSorted;
        final n = songs.length;
        final ms = songs.fold<int>(0, (int a, Track t) => a + t.durationMs);
        final albumsMap = groupTracks(songs, (Track t) => t.album, 'Unknown album');
        final albums = albumsMap.length;
        final folders = songs.map((Track t) => t.folder.trim().isEmpty ? 'Single songs' : t.folder.trim()).toSet().length;
        final artists = songs.map((Track t) => t.artist.trim().isEmpty ? 'Unknown artist' : t.artist.trim()).toSet().length;

        int distinct(String Function(Track) by, String fb) => songs.map((Track t) {
          final v = by(t).trim();
          return v.isEmpty ? fb : v;
        }).toSet().length;

        final hi = songs.where((Track t) => t.hiRes).length;
        final qHi = songs.where((Track t) => t.hiRes).toList();
        List<Track> recentAdded() => (List<Track>.of(s.library)..sort((Track a, Track b) => b.modified.compareTo(a.modified))).take(50).toList();
        List<Track> recentPlayed() => (s.library.where((Track t) => t.lastPlayed > 0).toList()..sort((Track a, Track b) => b.lastPlayed.compareTo(a.lastPlayed))).take(50).toList();
        List<Track> mostPlayed() => (s.library.where((Track t) => t.plays > 0).toList()..sort((Track a, Track b) => b.plays.compareTo(a.plays))).take(25).toList();

        void groups(String title, FaIconData icon, String Function(Track) by, String fb) =>
            _open(context, GroupListScreen(state: s, title: title, icon: icon, groups: () => groupTracks(s.songsSorted, by, fb)));
        void list(String title, List<Track> Function() source) => _open(context, TrackListScreen(state: s, title: title, source: source));

        final mq = MediaQuery.of(context);
        final land = mq.orientation == Orientation.landscape && mq.size.width >= 560;
        final cols = land ? (mq.size.width - 68 >= 760 ? 4 : 3) : (mq.size.width >= 700 ? 3 : 2);

        final playedL = recentPlayed();
        final addedL = recentAdded();
        final tintArt = () {
          if (s.current?.art != null && coverFile(s.current?.art) != null) return s.current!.art;
          for (final t in (playedL.isNotEmpty ? playedL : addedL)) {
            if (t.art != null && coverFile(t.art) != null) return t.art;
          }
          return null;
        }();

        final allCats = <_Cat>[
          _Cat('All Songs', Fa.music_note_rounded, const Color(0xFF4F8CFF), n, () => _open(context, TrackListScreen(state: s, title: 'All Songs', source: () => s.songsSorted, allSongs: true))),
          _Cat('Playlists', Fa.queue_music_rounded, const Color(0xFFE85D88), s.playlists.length, () => _open(context, PlaylistsScreen(state: s))),
          _Cat('Albums', Fa.album_rounded, const Color(0xFF9D7CFF), albums, () => groups('Albums', Fa.album_rounded, (Track t) => t.album, 'Unknown album')),
          _Cat('Artists', Fa.mic_rounded, const Color(0xFFB08CF0), artists, () => groups('Artists', Fa.mic_rounded, (Track t) => t.artist, 'Unknown artist')),
          _Cat('Folders', Fa.folder_rounded, const Color(0xFF38BDF8), folders, () => groups('Folders', Fa.folder_rounded, (Track t) => t.folder, 'Single songs')),
          _Cat('Genres', Fa.graphic_eq_rounded, const Color(0xFF10B981), distinct((Track t) => t.genre, 'Unknown genre'), () => groups('Genres', Fa.graphic_eq_rounded, (Track t) => t.genre, 'Unknown genre')),
          _Cat('Album Artists', Fa.groups_rounded, const Color(0xFF8E9AE6), distinct((Track t) => t.albumArtist, 'Unknown artist'), () => groups('Album Artists', Fa.groups_rounded, (Track t) => t.albumArtist, 'Unknown artist')),
          _Cat('Years', Fa.calendar_month_rounded, const Color(0xFF4FC3D9), distinct((Track t) => t.year, 'Unknown year'), () => groups('Years', Fa.calendar_month_rounded, (Track t) => t.year, 'Unknown year')),
          _Cat('Composers', Fa.draw_rounded, const Color(0xFF4FCF9A), distinct((Track t) => t.composer, 'Unknown composer'), () => groups('Composers', Fa.draw_rounded, (Track t) => t.composer, 'Unknown composer')),
          _Cat('Queue', Fa.format_list_numbered_rounded, const Color(0xFFF0B24F), s.queue.length, () => _open(context, _QueuePage(state: s))),
          _Cat('Recently Added', Fa.schedule_rounded, const Color(0xFF4FB3D9), addedL.length, () => list('Recently Added', recentAdded)),
          _Cat('Recently Played', Fa.history_rounded, const Color(0xFF8C7AE6), playedL.length, () => list('Recently Played', recentPlayed)),
          _Cat('Most Played', Fa.local_fire_department_rounded, const Color(0xFFFF7A45), mostPlayed().length, () => list('Most Played', mostPlayed)),
        ];

        final pinnedNames = _pinnedNames;
        final pinnedCats = <_Cat>[
          for (final name in pinnedNames)
            if (allCats.any((_Cat c) => c.name == name)) allCats.firstWhere((_Cat c) => c.name == name),
        ];
        final displayedCats = _classicLargeGrid ? allCats : (pinnedCats.isEmpty ? allCats.take(6).toList() : pinnedCats);

        // The new menu (wide All Songs tile, orbit tiles, pills) replaces the chip rail and the compact
        // grid. The classic large grid and an empty library keep the old layout.
        final useMenu = n > 0 && !_classicLargeGrid;
        final shownNames = displayedCats.map((_Cat c) => c.name).toSet();
        MenuCat mc(_Cat c) => MenuCat(c.name, c.icon, c.color, c.count, c.onTap);
        final menuShown = <MenuCat>[for (final c in displayedCats) mc(c)];
        final menuMore = <MenuCat>[
          for (final c in allCats)
            if (!shownNames.contains(c.name)) mc(c),
          if (hi > 0) MenuCat('Hi-Res', Fa.bolt_rounded, const Color(0xFFFFC857), hi, () => list('Hi-Res Audio', () => qHi)),
        ];

        final albumEntries = albumsMap.entries.take(2).toList();
        final showcaseTracks = (addedL.isNotEmpty ? addedL : songs).take(6).toList();

        final filterChips = <_FilterChipData>[
          _FilterChipData('Overview', null, Colors.white, () {}, active: true),
          _FilterChipData('Folders ($folders)', Fa.folder_rounded, const Color(0xFFF59E0B), () => groups('Folders', Fa.folder_rounded, (Track t) => t.folder, 'Single songs')),
          _FilterChipData('Album Artists (${distinct((Track t) => t.albumArtist, 'Unknown artist')})', Fa.groups_rounded, const Color(0xFF9D7CFF), () => groups('Album Artists', Fa.groups_rounded, (Track t) => t.albumArtist, 'Unknown artist')),
          _FilterChipData('Years (${distinct((Track t) => t.year, 'Unknown year')})', Fa.calendar_month_rounded, const Color(0xFF38BDF8), () => groups('Years', Fa.calendar_month_rounded, (Track t) => t.year, 'Unknown year')),
          _FilterChipData('Composers (${distinct((Track t) => t.composer, 'Unknown composer')})', Fa.draw_rounded, const Color(0xFF34D399), () => groups('Composers', Fa.draw_rounded, (Track t) => t.composer, 'Unknown composer')),
          _FilterChipData('Queue (${s.queue.length})', Fa.format_list_numbered_rounded, const Color(0xFFFBBF24), () => _open(context, _QueuePage(state: s))),
          if (hi > 0)
            _FilterChipData('Hi-Res ($hi)', Fa.bolt_rounded, const Color(0xFFFFC857), () => list('Hi-Res Audio', () => qHi)),
        ];

        return Stack(
          children: [
            _TintLayer(path: tintArt, accent: accent),
            CustomScrollView(
              slivers: [
                // 1. PROTOTYPE 3.0 HEADER (Search, Customize Grid, Settings Gear)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            const Expanded(
                              child: Text(
                                'Your Library',
                                style: TextStyle(
                                  fontSize: 28,
                                  height: 1.1,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: -0.8,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                            if (s.busy)
                              const Padding(
                                padding: EdgeInsets.only(right: 8),
                                child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                              ),
                            _HeaderIconBtn(
                              icon: Fa.search_rounded,
                              tooltip: 'Search songs',
                              onTap: () => _open(
                                context,
                                TrackListScreen(
                                  state: s,
                                  title: 'All Songs',
                                  source: () => s.songsSorted,
                                  allSongs: true,
                                  startSearch: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            _HeaderIconBtn(
                              icon: Fa.grid_view_rounded,
                              tooltip: 'Customize pinned tiles',
                              onTap: () => _showCustomizeGridSheet(context, allCats, accent),
                            ),
                            const SizedBox(width: 8),
                            _HeaderIconBtn(
                              icon: Fa.settings_outlined,
                              tooltip: 'Settings & Library Options',
                              active: s.prefs.eqOn,
                              accent: accent,
                              onTap: () => _showSettingsAndLibrarySheet(context, accent),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Expanded(
                              child: Text.rich(
                                TextSpan(
                                  style: TextStyle(fontSize: 12.5, color: Colors.white.withAlpha(kTextSecondaryAlpha), fontWeight: FontWeight.w500),
                                  children: [
                                    TextSpan(
                                      text: '$n songs',
                                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                                    ),
                                    const TextSpan(text: '  •  '),
                                    TextSpan(text: '$albums album${albums == 1 ? '' : 's'}'),
                                    if (ms > 0) ...[
                                      const TextSpan(text: '  •  '),
                                      TextSpan(text: _dur(ms)),
                                    ],
                                    if (s.metaRunning && n > 0)
                                      TextSpan(
                                        text: '  •  Reading tags ${n - s.metaPending}/$n',
                                        style: TextStyle(color: lighter(accent), fontWeight: FontWeight.w600),
                                      ),
                                  ],
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                              decoration: BoxDecoration(
                                color: accent.withAlpha(28),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: accent.withAlpha(90)),
                              ),
                              child: Text(
                                hi > 0 ? '$hi HI-RES' : 'FLAC',
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.6,
                                  color: lighter(accent),
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (s.lostTrees.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
                            decoration: glass(radius: 16),
                            child: Row(
                              children: [
                                const FaIcon(Fa.folder_off_outlined, color: Color(0xFFFFB74D), size: 20),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Text('Restore your music folder', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                                      Text(
                                        'Reconnect ${s.lostTrees.length} folder${s.lostTrees.length > 1 ? 's' : ''} to restore your songs.',
                                        style: TextStyle(fontSize: 11.5, color: Colors.white.withAlpha(135)),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Cta(
                                  label: 'Restore',
                                  icon: Fa.refresh_rounded,
                                  accent: accent,
                                  compact: true,
                                  onTap: () async => toast(context, await s.addFolder()),
                                ),
                              ],
                            ),
                          ),
                        ],
                        if (n == 0) ...[
                          const SizedBox(height: 14),
                          _AddMusicCard(state: s),
                        ],
                        if (n > 0) ...[
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: _Press(
                                  child: SizedBox(
                                    height: 42,
                                    child: ElevatedButton.icon(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: accent,
                                        foregroundColor: const Color(0xFF08080C),
                                        elevation: 0,
                                        shape: const StadiumBorder(),
                                      ),
                                      onPressed: () {
                                        tapFeedback(s);
                                        s.shuffleAll();
                                      },
                                      icon: const FaIcon(Fa.shuffle_rounded, size: 17),
                                      label: const Text(
                                        'Shuffle all',
                                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: _Press(
                                  child: SizedBox(
                                    height: 42,
                                    child: OutlinedButton.icon(
                                      style: OutlinedButton.styleFrom(
                                        backgroundColor: const Color(0xFF14141F),
                                        foregroundColor: Colors.white,
                                        side: BorderSide(color: Colors.white.withAlpha(24)),
                                        shape: const StadiumBorder(),
                                      ),
                                      onPressed: () {
                                        tapFeedback(s);
                                        s.playFrom(s.songsSorted, 0, all: true);
                                      },
                                      icon: const FaIcon(Fa.play_arrow_rounded, size: 19),
                                      label: const Text(
                                        'Play all',
                                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),

                // 2. LIBRARY MENU (new)
                if (useMenu)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(18, 12, 18, 6),
                      child: LibraryMenu(
                        state: s,
                        shown: menuShown,
                        more: menuMore,
                        pool: addedL,
                        songs: songs,
                        cols: cols,
                        heroSub: '$n song${n == 1 ? '' : 's'}${ms > 0 ? '  ·  ${_dur(ms)}' : ''}',
                        onCustomize: () => _showCustomizeGridSheet(context, allCats, accent),
                      ),
                    ),
                  ),

                // 2b. HORIZONTAL FILTER CHIP RAIL (classic layout)
                if (n > 0 && !useMenu)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 12, bottom: 10),
                      child: SizedBox(
                        height: 32,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 18),
                          itemCount: filterChips.length,
                          separatorBuilder: (BuildContext _, int __) => const SizedBox(width: 7),
                          itemBuilder: (BuildContext _, int i) {
                            final chip = filterChips[i];
                            return GestureDetector(
                              onTap: chip.onTap,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12),
                                decoration: BoxDecoration(
                                  color: chip.active ? Colors.white : const Color(0xFF12121A),
                                  borderRadius: BorderRadius.circular(99),
                                  border: Border.all(
                                    color: chip.active ? Colors.white : Colors.white.withAlpha(20),
                                  ),
                                ),
                                alignment: Alignment.center,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (chip.icon != null) ...[
                                      FaIcon(chip.icon, size: 13.5, color: chip.color),
                                      const SizedBox(width: 5),
                                    ],
                                    Text(
                                      chip.label,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: chip.active ? FontWeight.w800 : FontWeight.w600,
                                        color: chip.active ? const Color(0xFF08080C) : Colors.white.withAlpha(205),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  ),

                // 3. 2x3 COMPACT PINNED CATEGORY GRID (classic layout)
                if (!useMenu)
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  sliver: SliverList(
                    delegate: SliverChildListDelegate([
                      for (var i = 0; i < displayedCats.length; i += cols)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: SizedBox(
                            height: _classicLargeGrid ? (cols > 2 ? 104 : 110) : 52,
                            child: Row(
                              children: [
                                for (var j = 0; j < cols; j++) ...[
                                  if (j > 0) const SizedBox(width: 8),
                                  Expanded(
                                    child: i + j < displayedCats.length
                                        ? _Press(
                                      child: _classicLargeGrid
                                          ? _CatCard(cat: displayedCats[i + j])
                                          : _CompactCatTile(cat: displayedCats[i + j]),
                                    )
                                        : const SizedBox.shrink(),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                    ]),
                  ),
                ),

                // 4. RECENTLY ADDED & TRACKS
                if (n > 0)
                  SliverToBoxAdapter(
                    child: Padding(
                      // Bottom 12 (was 24): together with the end-of-list spacer
                      // below, 24 left a visibly excessive empty gap between
                      // the last song and the mini player (user feedback).
                      padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text(
                                'Recently Added & Tracks',
                                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, letterSpacing: -0.3),
                              ),
                              GestureDetector(
                                onTap: () => list('Recently Added', recentAdded),
                                child: Padding(
                                  // Bigger hit area + readable contrast (was a
                                  // bare 12px text at alpha 140).
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                                  child: Text(
                                    'See all',
                                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white.withAlpha(kTextSecondaryAlpha)),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 9),
                          if (albumEntries.isNotEmpty) ...[
                            Row(
                              children: [
                                for (var i = 0; i < albumEntries.length; i++) ...[
                                  if (i > 0) const SizedBox(width: 8),
                                  Expanded(
                                    child: _FeaturedAlbumTile(
                                      albumName: albumEntries[i].key,
                                      tracks: albumEntries[i].value,
                                      accent: accent,
                                      onTap: () => _open(
                                        context,
                                        TrackListScreen(
                                          state: s,
                                          title: albumEntries[i].key,
                                          source: () => albumEntries[i].value,
                                          editArtist: 2,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 8),
                          ],
                          for (var i = 0; i < showcaseTracks.length; i++) ...[
                            if (i > 0) const SizedBox(height: 7),
                            _ShowcaseTrackCard(
                              track: showcaseTracks[i],
                              active: identical(showcaseTracks[i], s.current),
                              accent: accent,
                              onTap: () {
                                tapFeedback(s);
                                s.playFrom(addedL.isNotEmpty ? addedL : songs, i);
                              },
                              onQueue: () async {
                                tapFeedback(s);
                                toast(context, await s.addToQueue(showcaseTracks[i]));
                              },
                            ),
                          ],
                          if (playedL.isNotEmpty) ...[
                            const SizedBox(height: 14),
                            _Resume(
                              t: playedL.first,
                              accent: accent,
                              onTap: () {
                                tapFeedback(s);
                                s.playFrom(playedL, 0);
                              },
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                // Room to scroll past the mini player and the bottom bar:
                // exactly the overlay height Shell passes in (was +8 on top,
                // which stacked with the section padding into too much air).
                SliverToBoxAdapter(child: SizedBox(height: MediaQuery.of(context).padding.bottom)),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _FilterChipData {
  final String label;
  final FaIconData? icon;
  final Color color;
  final VoidCallback onTap;
  final bool active;
  const _FilterChipData(this.label, this.icon, this.color, this.onTap, {this.active = false});
}

class _HeaderIconBtn extends StatelessWidget {
  final FaIconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool active;
  final Color? accent;

  const _HeaderIconBtn({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.active = false,
    this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final c = accent ?? const Color(0xFF9D8DF1);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(99),
          onTap: onTap,
          // 40dp visual (was 34) — closer to the 48dp minimum touch target,
          // without changing the header layout.
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: active ? c.withAlpha(38) : const Color(0xFF14141F),
              border: Border.all(
                color: active ? c.withAlpha(140) : Colors.white.withAlpha(20),
              ),
            ),
            child: FaIcon(
              icon,
              size: 17,
              color: active ? lighter(c) : Colors.white.withAlpha(195),
            ),
          ),
        ),
      ),
    );
  }
}

class _CompactCatTile extends StatelessWidget {
  final _Cat cat;
  const _CompactCatTile({required this.cat});

  @override
  Widget build(BuildContext context) {
    final c = cat.color;
    final radius = BorderRadius.circular(14);
    return Material(
      color: Colors.transparent,
      child: Ink(
        decoration: BoxDecoration(
          borderRadius: radius,
          color: const Color(0xFF12121A),
          border: Border.all(color: Colors.white.withAlpha(18)),
        ),
        child: InkWell(
          borderRadius: radius,
          onTap: cat.onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(9),
                    color: c.withAlpha(34),
                    border: Border.all(color: c.withAlpha(70)),
                  ),
                  child: FaIcon(cat.icon, size: 16, color: lighter(c)),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    cat.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.2,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Text(
                  '${cat.count}',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: cat.name == 'All Songs' ? lighter(c) : Colors.white.withAlpha(115),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FeaturedAlbumTile extends StatelessWidget {
  final String albumName;
  final List<Track> tracks;
  final Color accent;
  final VoidCallback onTap;

  const _FeaturedAlbumTile({
    required this.albumName,
    required this.tracks,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final first = tracks.first;
    final art = tracks.firstWhere((Track t) => t.art != null, orElse: () => first).art;
    final artist = first.artist.trim().isEmpty ? 'Unknown artist' : first.artist.trim();
    final year = first.year.trim();
    final sub = year.isEmpty ? artist : '$artist • $year';
    final radius = BorderRadius.circular(15);

    return _Press(
      child: Material(
        color: Colors.transparent,
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: radius,
            color: const Color(0xFF12121A),
            border: Border.all(color: Colors.white.withAlpha(18)),
          ),
          child: InkWell(
            borderRadius: radius,
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(9),
              child: Row(
                children: [
                  _Art(path: art, seed: albumName, size: 44, radius: 11),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        // Frozen marquee (an album card is not a playing track):
                        // static text, ellipsis if it does not fit.
                        MarqueeText(
                          albumName,
                          active: false,
                          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 1),
                        MarqueeText(
                          sub,
                          active: false,
                          style: TextStyle(fontSize: 10.5, color: Colors.white.withAlpha(kTextSecondaryAlpha)),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${tracks.length} track${tracks.length == 1 ? '' : 's'}',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: lighter(accent),
                          ),
                        ),
                      ],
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

class _ShowcaseTrackCard extends StatelessWidget {
  final Track track;
  final bool active;
  final Color accent;
  final VoidCallback onTap;
  final VoidCallback onQueue;

  const _ShowcaseTrackCard({
    required this.track,
    required this.active,
    required this.accent,
    required this.onTap,
    required this.onQueue,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(14);
    final artist = track.artist.trim().isEmpty ? 'Unknown artist' : track.artist.trim();
    final album = track.album.trim();
    final sub = album.isEmpty ? artist : '$artist • $album';

    return _Press(
      child: Material(
        color: Colors.transparent,
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: radius,
            color: active ? accent.withAlpha(24) : const Color(0xFF12121A),
            border: Border.all(
              color: active ? accent.withAlpha(110) : Colors.white.withAlpha(16),
            ),
          ),
          child: InkWell(
            borderRadius: radius,
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(
                children: [
                  _Art(path: track.art, seed: track.title, size: 38, radius: 10),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Marquee: long titles scroll instead of truncating —
                        // only when this is the playing track, otherwise frozen.
                        MarqueeText(
                          track.title,
                          active: active,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: active ? lighter(accent) : Colors.white,
                          ),
                        ),
                        const SizedBox(height: 1),
                        MarqueeText(
                          sub,
                          active: active,
                          style: TextStyle(fontSize: 10.5, color: Colors.white.withAlpha(kTextSecondaryAlpha)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _trackTime(track.durationMs),
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: Colors.white.withAlpha(kTextTertiaryAlpha),
                    ),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    // Default density = 48dp touch target (compact was ~32dp).
                    tooltip: 'Add to queue',
                    icon: FaIcon(Fa.playlist_add_rounded, size: 19, color: Colors.white.withAlpha(150)),
                    onPressed: onQueue,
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

class _Press extends StatefulWidget {
  final Widget child;
  const _Press({required this.child});
  @override
  State<_Press> createState() => _PressState();
}

class _PressState extends State<_Press> {
  bool down = false;
  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (PointerDownEvent _) => setState(() => down = true),
      onPointerUp: (PointerUpEvent _) => setState(() => down = false),
      onPointerCancel: (PointerCancelEvent _) => setState(() => down = false),
      child: AnimatedScale(scale: down ? 0.97 : 1.0, duration: const Duration(milliseconds: 120), child: widget.child),
    );
  }
}

class _Cat {
  final String name;
  final FaIconData icon;
  final Color color;
  final int count;
  final VoidCallback onTap;
  const _Cat(this.name, this.icon, this.color, this.count, this.onTap);
}

class _CatCard extends StatelessWidget {
  final _Cat cat;
  const _CatCard({required this.cat});

  @override
  Widget build(BuildContext context) {
    final c = cat.color;
    final radius = BorderRadius.circular(22);
    return Material(
      color: Colors.transparent,
      child: Ink(
        decoration: BoxDecoration(
          borderRadius: radius,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [c.withAlpha(66), Colors.white.withAlpha(9)],
            stops: const [0, 0.7],
          ),
          border: Border.all(color: c.withAlpha(77)),
        ),
        child: InkWell(
          borderRadius: radius,
          onTap: cat.onTap,
          child: ClipRRect(
            borderRadius: radius,
            child: Stack(
              children: [
                Positioned(
                  right: -8,
                  bottom: -14,
                  child: Transform.rotate(
                    angle: -0.21,
                    child: FaIcon(cat.icon, size: 76, color: Colors.white.withAlpha(18)),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(14),
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [c, darker(c, 0.45)],
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: c.withAlpha(120),
                                  blurRadius: 22,
                                  offset: const Offset(0, 8),
                                  spreadRadius: -6,
                                ),
                              ],
                            ),
                            child: FaIcon(cat.icon, size: 20, color: Colors.white),
                          ),
                          cat.count > 0
                              ? Text(
                            '${cat.count}',
                            style: TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.w900,
                              letterSpacing: -0.8,
                              color: Colors.white.withAlpha(235),
                            ),
                          )
                              : Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              'empty',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: Colors.white.withAlpha(100),
                              ),
                            ),
                          ),
                        ],
                      ),
                      Text(
                        cat.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

final Map<String, Color> _tintCache = <String, Color>{};

Future<Color?> _tintOf(String? path) async {
  final f = coverFile(path);
  if (f == null) return null;
  final hit = _tintCache[f.path];
  if (hit != null) return hit;
  try {
    final bytes = await f.readAsBytes();
    final codec = await ui.instantiateImageCodec(bytes, targetWidth: 24, targetHeight: 24);
    final frame = await codec.getNextFrame();
    final bd = await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (bd == null) return null;
    double r = 0, g = 0, b = 0, w = 0;
    for (var i = 0; i + 3 < bd.lengthInBytes; i += 4) {
      final R = bd.getUint8(i), G = bd.getUint8(i + 1), B = bd.getUint8(i + 2);
      final mx = math.max(R, math.max(G, B)), mn = math.min(R, math.min(G, B));
      final sat = mx == 0 ? 0.0 : (mx - mn) / mx;
      var wt = 0.1 + sat * sat * 3;
      if (mx < 45) wt *= 0.1;
      r += R * wt;
      g += G * wt;
      b += B * wt;
      w += wt;
    }
    if (w <= 0) return null;
    final hsl = HSLColor.fromColor(Color.fromARGB(255, (r / w).round(), (g / w).round(), (b / w).round()));
    final c = hsl.withSaturation(hsl.saturation.clamp(0.35, 0.8).toDouble()).withLightness(hsl.lightness.clamp(0.26, 0.46).toDouble()).toColor();
    _tintCache[f.path] = c;
    return c;
  } catch (_) {
    return null;
  }
}

class _TintLayer extends StatelessWidget {
  final String? path;
  final Color accent;
  const _TintLayer({required this.path, required this.accent});

  @override
  Widget build(BuildContext context) {
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      height: 360,
      child: IgnorePointer(
        child: FutureBuilder<Color?>(
          key: ValueKey<String?>(path),
          future: _tintOf(path),
          builder: (BuildContext context, AsyncSnapshot<Color?> snap) {
            final c = snap.data ?? accent;
            return TweenAnimationBuilder<Color?>(
              tween: ColorTween(begin: accent, end: c),
              duration: const Duration(milliseconds: 700),
              builder: (BuildContext _, Color? v, Widget? __) => DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [(v ?? c).withAlpha(110), (v ?? c).withAlpha(32), Colors.transparent],
                    stops: const [0, 0.48, 1],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _Resume extends StatelessWidget {
  final Track t;
  final Color accent;
  final VoidCallback onTap;
  const _Resume({required this.t, required this.accent, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(22);
    return _Press(
      child: Material(
        color: Colors.transparent,
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: r,
            color: const Color(0xFF12121A),
            border: Border.all(color: Colors.white.withAlpha(22)),
          ),
          child: InkWell(
            borderRadius: r,
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Row(
                children: [
                  _Art(path: t.art, seed: t.title, size: 50, radius: 13),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Pick up where you left off',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: lighter(accent)),
                        ),
                        const SizedBox(height: 2),
                        MarqueeText(
                          t.title,
                          active: false, // a resume suggestion, not the playing track: frozen
                          style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, letterSpacing: -0.2),
                        ),
                        MarqueeText(
                          t.artist.isEmpty ? 'Unknown artist' : t.artist,
                          active: false,
                          style: TextStyle(fontSize: 11.5, color: Colors.white.withAlpha(kTextSecondaryAlpha)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    width: 48,
                    height: 48,
                    decoration: const BoxDecoration(shape: BoxShape.circle, color: Colors.white),
                    child: const FaIcon(Fa.play_arrow_rounded, size: 26, color: Color(0xFF0B0B10)),
                  ),
                  const SizedBox(width: 4),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Art extends StatelessWidget {
  final String? path;
  final String seed;
  final double size, radius;
  const _Art({required this.path, required this.seed, required this.size, required this.radius});

  @override
  Widget build(BuildContext context) {
    if (coverFile(path) != null) return Cover(path: path, size: size, radius: radius);
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Container(
        width: size,
        height: size,
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF282834), Color(0xFF181822)],
          ),
        ),
        alignment: Alignment.center,
        child: FaIcon(Fa.music_note_rounded, size: size * 0.4, color: const Color(0xFF8E8E98)),
      ),
    );
  }
}

class _QueuePage extends StatelessWidget {
  final AppState state;
  const _QueuePage({required this.state});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBg,
      bottomNavigationBar: SubNavBar(state: state),
      body: SafeArea(
        child: Column(
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: IconButton(
                icon: const FaIcon(Fa.arrow_back_rounded),
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ),
            Expanded(child: QueueScreen(state: state)),
          ],
        ),
      ),
    );
  }
}

class _AddMusicCard extends StatelessWidget {
  final AppState state;
  const _AddMusicCard({required this.state});

  @override
  Widget build(BuildContext context) {
    final accent = accentOf(state);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: glass(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(shape: BoxShape.circle, color: const Color(0xFF7C8CFF).withAlpha(77)),
                child: const FaIcon(Fa.add_rounded, color: Color(0xFF7C8CFF)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Add your music', style: TextStyle(fontWeight: FontWeight.w800)),
                    Text('Link a folder and Athana remembers it.', style: TextStyle(fontSize: 12, color: Colors.white.withAlpha(128))),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              Cta(label: 'Link music folder', icon: Fa.folder_open_rounded, accent: accent, compact: true, onTap: () async => toast(context, await state.addFolder())),
              Cta(label: 'Google Drive', icon: Fa.add_to_drive_rounded, accent: accent, ghost: true, compact: true, onTap: () => addFromDrive(context, state)),
              Cta(label: 'Pick songs', icon: Fa.audio_file_outlined, accent: accent, ghost: true, compact: true, onTap: () async => toast(context, await state.addFiles())),
            ],
          ),
        ],
      ),
    );
  }
}

class TrackListScreen extends StatefulWidget {
  final AppState state;
  final String title;
  final List<Track> Function() source;
  final bool allSongs;
  final Playlist? playlist;
  final int editArtist;
  final bool startSearch;
  const TrackListScreen({
    super.key,
    required this.state,
    required this.title,
    required this.source,
    this.allSongs = false,
    this.playlist,
    this.editArtist = 0,
    this.startSearch = false,
  });

  @override
  State<TrackListScreen> createState() => _TrackListScreenState();
}

class _TrackListScreenState extends State<TrackListScreen> {
  final TextEditingController _q = TextEditingController();
  late bool _searching = widget.startSearch;

  AppState get state => widget.state;
  String get title => widget.title;
  List<Track> Function() get source => widget.source;
  bool get allSongs => widget.allSongs;
  Playlist? get playlist => widget.playlist;
  int get editArtist => widget.editArtist;

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBg,
      bottomNavigationBar: SubNavBar(state: state),
      body: ListenableBuilder(
        listenable: state,
        builder: (BuildContext context, Widget? _) {
          final accent = accentOf(state);
          final everything = source();
          final q = _searching ? _q.text.trim() : '';
          final list = q.isEmpty ? everything : everything.where((Track t) => trackMatches(t, q)).toList();
          final whole = allSongs && q.isEmpty;
          return Backdrop(
            accent: accent,
            child: SafeArea(
              bottom: false,
              child: Column(
                children: [
                  _TopBar(
                    title: playlist?.name ?? title,
                    searching: _searching,
                    onSearch: () => setState(() {
                      _searching = !_searching;
                      if (!_searching) _q.clear();
                    }),
                    trailing: (playlist == null && editArtist == 0)
                        ? null
                        : playlist == null
                        ? IconButton(
                      tooltip: 'Edit artist',
                      icon: const FaIcon(Fa.edit_outlined),
                      onPressed: list.isEmpty
                          ? null
                          : () async {
                        await showEditDialog(context, state, group: list);
                        if (editArtist == 1 && context.mounted) Navigator.of(context).maybePop();
                      },
                    )
                        : PopupMenuButton<String>(
                      icon: const FaIcon(Fa.more_vert_rounded),
                      onSelected: (String v) async {
                        final pl = playlist!;
                        if (v == 'rename') {
                          final n = await askName(context, 'Rename playlist', pl.name);
                          if (n != null) state.renamePlaylist(pl, n);
                        } else {
                          state.deletePlaylist(pl);
                          if (context.mounted) Navigator.of(context).maybePop();
                        }
                      },
                      itemBuilder: (BuildContext c) => const [
                        PopupMenuItem<String>(value: 'rename', child: Text('Rename')),
                        PopupMenuItem<String>(value: 'delete', child: Text('Delete playlist')),
                      ],
                    ),
                  ),
                  if (_searching)
                    SearchBox(
                      controller: _q,
                      hint: 'Search in $title',
                      info: q.isEmpty ? '${everything.length} songs' : '${list.length} result${list.length == 1 ? '' : 's'}',
                      onChanged: (String _) => setState(() {}),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          Cta(
                            label: 'Play',
                            icon: Fa.play_arrow_rounded,
                            accent: accent,
                            ghost: true,
                            compact: true,
                            onTap: list.isEmpty
                                ? null
                                : () {
                              tapFeedback(state);
                              state.playFrom(list, 0, all: whole);
                            },
                          ),
                          Cta(
                            label: 'Shuffle',
                            icon: Fa.shuffle_rounded,
                            accent: accent,
                            ghost: true,
                            compact: true,
                            onTap: list.isEmpty
                                ? null
                                : () {
                              tapFeedback(state);
                              final l = List<Track>.of(list)..shuffle();
                              state.shuffle = true;
                              state.prefs.shuffleSaved = true;
                              state.savePrefs();
                              state.playFrom(l, 0, all: whole);
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    child: list.isEmpty
                        ? Center(
                      child: Text(
                        q.isEmpty ? 'Nothing here yet.' : 'No songs found',
                        style: TextStyle(color: Colors.white.withAlpha(100)),
                      ),
                    )
                        : _AzList(
                      key: ValueKey<String>('az$q'),
                      accent: accent,
                      rowHeight: state.prefs.compact ? 54 : (state.prefs.showMeta ? 76 : 68),
                      titles: (whole && list.length >= 40) ? [for (final t in list) t.title] : null,
                      count: list.length,
                      itemBuilder: (BuildContext c, int i) {
                        final t = list[i];
                        return TrackRow(
                          state: state,
                          track: t,
                          active: identical(t, state.current),
                          onTap: () {
                            tapFeedback(state);
                            state.playFrom(list, i, all: whole);
                          },
                          trailing: playlist == null
                              ? null
                              : IconButton(
                            tooltip: 'Remove from playlist',
                            icon: FaIcon(Fa.close_rounded, size: 20, color: Colors.white.withAlpha(128)),
                            onPressed: () => state.removeFromPlaylist(playlist!, t),
                          ),
                        );
                      },
                    ),
                  ),
                  MiniPlayer(state: state, docked: true),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class GroupListScreen extends StatefulWidget {
  final AppState state;
  final String title;
  final FaIconData icon;
  final Map<String, _TrackList> Function() groups;
  const GroupListScreen({super.key, required this.state, required this.title, required this.icon, required this.groups});

  @override
  State<GroupListScreen> createState() => _GroupListScreenState();
}

class _GroupListScreenState extends State<GroupListScreen> {
  final TextEditingController _q = TextEditingController();
  bool _searching = false;

  AppState get state => widget.state;
  String get title => widget.title;
  FaIconData get icon => widget.icon;

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isFolders = title == 'Folders';
    String label(String k) => isFolders ? k.split('/').last : k;
    return Scaffold(
      backgroundColor: kBg,
      bottomNavigationBar: SubNavBar(state: state),
      body: ListenableBuilder(
        listenable: state,
        builder: (BuildContext context, Widget? _) {
          final accent = accentOf(state);
          final groups = widget.groups();
          final q = _searching ? _q.text.trim() : '';
          final keys = [
            for (final e in groups.entries)
              if (q.isEmpty || label(e.key).toLowerCase().contains(q.toLowerCase()) || e.value.any((Track t) => trackMatches(t, q))) e.key,
          ];
          return Backdrop(
            accent: accent,
            child: SafeArea(
              bottom: false,
              child: Column(
                children: [
                  _TopBar(
                    title: title,
                    searching: _searching,
                    onSearch: () => setState(() {
                      _searching = !_searching;
                      if (!_searching) _q.clear();
                    }),
                  ),
                  if (_searching)
                    SearchBox(
                      controller: _q,
                      hint: 'Search in $title',
                      info: q.isEmpty ? '${groups.length} ${title.toLowerCase()}' : '${keys.length} result${keys.length == 1 ? '' : 's'}',
                      onChanged: (String _) => setState(() {}),
                    ),
                  Expanded(
                    child: keys.isEmpty
                        ? Center(
                      child: Text(
                        q.isEmpty ? 'Nothing here yet.' : 'Nothing found',
                        style: TextStyle(color: Colors.white.withAlpha(100)),
                      ),
                    )
                        : ListView.builder(
                      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                      itemCount: keys.length,
                      itemBuilder: (BuildContext c, int i) {
                        final k = keys[i];
                        final list = groups[k]!;
                        final art = list.firstWhere((Track t) => t.art != null, orElse: () => list.first).art;
                        final radius = BorderRadius.circular(16);
                        return Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                          child: Material(
                            color: Colors.transparent,
                            child: InkWell(
                              borderRadius: radius,
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (BuildContext _) => TrackListScreen(
                                    state: state,
                                    title: label(k),
                                    source: () => list,
                                    editArtist: title == 'Artists' ? 1 : (title == 'Albums' ? 2 : 0),
                                  ),
                                ),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(12, 9, 14, 9),
                                child: Row(
                                  children: [
                                    art != null
                                        ? Cover(path: art, size: 46, radius: 12)
                                        : Container(
                                      width: 46,
                                      height: 46,
                                      decoration: BoxDecoration(
                                        color: Colors.white.withAlpha(20),
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: FaIcon(icon, color: Colors.white.withAlpha(90)),
                                    ),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            label(k),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                                          ),
                                          Text(
                                            '${list.length} song${list.length == 1 ? '' : 's'}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(fontSize: 12, color: Colors.white.withAlpha(128)),
                                          ),
                                        ],
                                      ),
                                    ),
                                    FaIcon(Fa.chevron_right_rounded, size: 20, color: Colors.white.withAlpha(76)),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  MiniPlayer(state: state, docked: true),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  final String title;
  final Widget? trailing;
  final VoidCallback? onSearch;
  final bool searching;
  const _TopBar({required this.title, this.trailing, this.onSearch, this.searching = false});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 16, 6),
      child: Row(
        children: [
          IconButton(icon: const FaIcon(Fa.arrow_back_rounded), onPressed: () => Navigator.of(context).maybePop()),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: -0.5),
            ),
          ),
          if (onSearch != null)
            IconButton(
              tooltip: searching ? 'Close search' : 'Search',
              icon: FaIcon(searching ? Fa.search_off_rounded : Fa.search_rounded),
              onPressed: onSearch,
            ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

class PlaylistsScreen extends StatelessWidget {
  final AppState state;
  const PlaylistsScreen({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBg,
      bottomNavigationBar: SubNavBar(state: state),
      body: ListenableBuilder(
        listenable: state,
        builder: (BuildContext context, Widget? _) {
          final accent = accentOf(state);
          final pls = state.playlists;
          final radius = BorderRadius.circular(16);
          return Backdrop(
            accent: accent,
            child: SafeArea(
              bottom: false,
              child: Column(
                children: [
                  const _TopBar(title: 'Playlists'),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Cta(
                        label: 'New playlist',
                        icon: Fa.add_rounded,
                        accent: accent,
                        ghost: true,
                        compact: true,
                        onTap: () async {
                          final n = await askName(context, 'New playlist');
                          if (n != null) state.createPlaylist(n);
                        },
                      ),
                    ),
                  ),
                  Expanded(
                    child: pls.isEmpty
                        ? Padding(
                      padding: const EdgeInsets.all(32),
                      child: Align(
                        alignment: Alignment.topCenter,
                        child: Text(
                          'Create a playlist, then add songs with the + button on any song.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.white.withAlpha(110)),
                        ),
                      ),
                    )
                        : ListView.builder(
                      itemCount: pls.length,
                      itemBuilder: (BuildContext c, int i) {
                        final p = pls[i];
                        final tracks = state.tracksOf(p);
                        final art = tracks.where((Track t) => t.art != null).map((Track t) => t.art).firstOrNull;
                        return Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                          child: Material(
                            color: Colors.transparent,
                            child: InkWell(
                              borderRadius: radius,
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (BuildContext _) => TrackListScreen(
                                    state: state,
                                    title: p.name,
                                    source: () => state.tracksOf(p),
                                    playlist: p,
                                  ),
                                ),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(12, 9, 14, 9),
                                child: Row(
                                  children: [
                                    art != null
                                        ? Cover(path: art, size: 46, radius: 12)
                                        : Container(
                                      width: 46,
                                      height: 46,
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFE0719A).withAlpha(60),
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: const FaIcon(Fa.queue_music_rounded, color: Color(0xFFE0719A)),
                                    ),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            p.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                                          ),
                                          Text(
                                            '${tracks.length} of ${p.items.length} songs loaded',
                                            style: TextStyle(fontSize: 12, color: Colors.white.withAlpha(128)),
                                          ),
                                        ],
                                      ),
                                    ),
                                    FaIcon(Fa.chevron_right_rounded, size: 20, color: Colors.white.withAlpha(76)),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  MiniPlayer(state: state, docked: true),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _AzList extends StatefulWidget {
  final Color accent;
  final double rowHeight;
  final List<String>? titles;
  final int count;
  final IndexedWidgetBuilder itemBuilder;
  const _AzList({super.key, required this.accent, required this.rowHeight, required this.titles, required this.count, required this.itemBuilder});

  @override
  State<_AzList> createState() => _AzListState();
}

class _AzListState extends State<_AzList> {
  final ScrollController _sc = ScrollController();
  static const String _letters = '#ABCDEFGHIJKLMNOPQRSTUVWXYZ';
  String? _shown;

  @override
  void dispose() {
    _sc.dispose();
    super.dispose();
  }

  String _letterOf(String t) {
    if (t.isEmpty) return '#';
    final c = t.substring(0, 1).toUpperCase();
    return RegExp(r'[A-Z]').hasMatch(c) ? c : '#';
  }

  int _indexFor(String letter) {
    final titles = widget.titles!;
    final from = _letters.indexOf(letter);
    for (var l = from; l < _letters.length; l++) {
      final ch = _letters[l];
      final i = titles.indexWhere((String t) => _letterOf(t) == ch);
      if (i >= 0) return i;
    }
    return titles.length - 1;
  }

  void _jumpTo(double dy, double height) {
    if (!_sc.hasClients) return;
    final n = _letters.length;
    final k = (dy / height * n).floor().clamp(0, n - 1);
    final letter = _letters[k];
    if (letter != _shown) setState(() => _shown = letter);
    final target = _indexFor(letter) * widget.rowHeight;
    _sc.jumpTo(target.clamp(0.0, _sc.position.maxScrollExtent).toDouble());
  }

  @override
  Widget build(BuildContext context) {
    final has = widget.titles != null;
    final list = ListView.builder(
      controller: _sc,
      padding: EdgeInsets.only(right: has ? 20 : 0),
      itemCount: widget.count,
      itemBuilder: widget.itemBuilder,
    );
    if (!has) return list;
    final present = <String>{for (final t in widget.titles!) _letterOf(t)};
    return Stack(
      children: [
        list,
        Positioned(
          right: 0,
          top: 6,
          bottom: 6,
          width: 22,
          child: LayoutBuilder(
            builder: (BuildContext c, BoxConstraints box) {
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onVerticalDragStart: (DragStartDetails d) => _jumpTo(d.localPosition.dy, box.maxHeight),
                onVerticalDragUpdate: (DragUpdateDetails d) => _jumpTo(d.localPosition.dy, box.maxHeight),
                onVerticalDragEnd: (_) => setState(() => _shown = null),
                onTapDown: (TapDownDetails d) => _jumpTo(d.localPosition.dy, box.maxHeight),
                onTapUp: (_) => setState(() => _shown = null),
                child: Column(
                  children: [
                    for (final ch in _letters.split(''))
                      Expanded(
                        child: Center(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              ch,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: present.contains(ch) ? lighter(widget.accent) : Colors.white.withAlpha(50),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
        if (_shown != null)
          Center(
            child: Container(
              width: 76,
              height: 76,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: Colors.black.withAlpha(200),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: Colors.white.withAlpha(40)),
              ),
              child: Text(_shown!, style: const TextStyle(fontSize: 36, fontWeight: FontWeight.w900)),
            ),
          ),
      ],
    );
  }
}