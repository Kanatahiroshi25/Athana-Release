import 'dart:async';

import 'package:flutter/cupertino.dart'
    show
        CupertinoActionSheet,
        CupertinoActionSheetAction,
        CupertinoAlertDialog,
        CupertinoDialogAction,
        CupertinoPageRoute,
        CupertinoSlidingSegmentedControl,
        CupertinoSwitch,
        showCupertinoDialog,
        showCupertinoModalPopup;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../changelog.dart';
import '../design.dart';
import '../drive.dart';
import '../lyrics.dart';
import '../native.dart';
import '../updates.dart';
import '../widgets.dart';
import 'analysis_screen.dart';
import 'eq_screen.dart';
import '../fa.dart';

typedef _StrMap = Map<String, String>;
typedef _StrSet = Set<String>;
typedef _DrivePair = (int, int);
typedef _JsonMap = Map<String, dynamic>;

/// Settings, in the style of Apple Music's own settings: grouped lists, a large collapsing title, iOS toggles.
class SettingsScreen extends StatelessWidget {
  final AppState state;
  const SettingsScreen({super.key, required this.state});

  void _closeSettings(BuildContext context) {
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else {
      kTab.value = 0;
    }
  }

  void _open(BuildContext context, String title, Widget Function(BuildContext) body) {
    Navigator.of(context).push(
      CupertinoPageRoute<void>(
        builder: (BuildContext ctx) => Scaffold(
          backgroundColor: const Color(0xFF08080C),
          body: SafeArea(
            bottom: false,
            child: ListenableBuilder(
              listenable: state,
              builder: (BuildContext c, Widget? w) => _LargeTitlePage(
                title: title,
                backLabel: 'Settings',
                onBack: () => Navigator.of(ctx).maybePop(),
                accent: accentOf(state),
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Material(
                      color: _kCell,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      clipBehavior: Clip.antiAlias,
                      child: _grouped(body(c)),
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

  /// Puts a hairline between the rows of a page, the way iOS grouped lists do.
  Widget _grouped(Widget body) {
    final List<Widget> kids = body is Column ? body.children : <Widget>[body];
    final out = <Widget>[];
    for (var i = 0; i < kids.length; i++) {
      final k = kids[i];
      final skip = i == 0 ||
          k is Divider ||
          kids[i - 1] is Divider ||
          k is SectionLabel ||
          kids[i - 1] is SectionLabel ||
          k is SizedBox ||
          kids[i - 1] is SizedBox;
      if (!skip) out.add(Divider(height: 0.5, thickness: 0.5, indent: 16, color: Colors.white.withAlpha(24)));
      out.add(k);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: out);
  }

  /// iOS-style icon: a small rounded square with a white glyph.
  Widget _ico(Color c, FaIconData i, {double size = 30}) {
    final base = Color.lerp(c, Colors.black, 0.1) ?? c;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.27),
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color.lerp(base, Colors.white, 0.16) ?? base, base]),
      ),
      child: FaIcon(i, size: size * 0.6, color: Colors.white),
    );
  }

  Widget _toggle(bool v, ValueChanged<bool> f) => CupertinoSwitch(value: v, onChanged: f, activeColor: accentOf(state));

  /// One row of a list: optional icon, title (and a grey line under it), a grey value on the right, and a chevron.
  Widget _cell({
    Widget? leading,
    required String title,
    String? sub,
    String? value,
    Widget? trailing,
    bool chevron = true,
    VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.white.withAlpha(20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 14, 8),
          child: Row(
            children: [
              if (leading != null) ...[leading, const SizedBox(width: 12)],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500, letterSpacing: -0.2)),
                    if (sub != null && sub.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(sub, style: TextStyle(fontSize: 12.5, height: 1.3, color: Colors.white.withAlpha(115))),
                      ),
                  ],
                ),
              ),
              if (value != null && value.isNotEmpty) ...[
                const SizedBox(width: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 150),
                  child: Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, color: Colors.white.withAlpha(125))),
                ),
              ],
              if (trailing != null) ...[const SizedBox(width: 8), trailing],
              if (chevron) ...[const SizedBox(width: 4), FaIcon(Fa.chevron_right_rounded, size: 22, color: Colors.white.withAlpha(70))],
            ],
          ),
        ),
      ),
    );
  }

  /// A row that opens one of the settings pages. (The grey line under the title is left out, Apple style.)
  Widget _row(
    BuildContext context,
    Color color,
    FaIconData icon,
    String title,
    String sub,
    String page,
    Widget Function(BuildContext) body, {
    String? badge,
    VoidCallback? go,
  }) {
    return _cell(leading: _ico(color, icon), title: title, value: badge, onTap: go ?? () => _open(context, page, body));
  }

  /// An inset grouped list: rounded card, hairlines between the rows.
  Widget _group(List<Widget> rows, {double indent = 58}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Material(
        color: _kCell,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0) Divider(height: 0.5, thickness: 0.5, indent: indent, color: Colors.white.withAlpha(24)),
              rows[i],
            ],
          ],
        ),
      ),
    );
  }

  Widget _groupHeader(String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 26, 20, 7),
      child: Text(
        text.toUpperCase(),
        style: TextStyle(fontSize: 12.5, letterSpacing: 0.4, fontWeight: FontWeight.w500, color: Colors.white.withAlpha(120)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (BuildContext context, Widget? _) {
        final p = state.prefs;
        final accent = accentOf(state);
        final netLabel = switch (p.networkMode) {
          0 => 'Always',
          2 => 'Wi-Fi Only',
          _ => 'Ask',
        };

        return ColoredBox(
          color: Colors.transparent, // the wallpaper / glow shows through, like the other tabs
          child: _LargeTitlePage(
            title: 'Settings',
            backLabel: 'Library',
            onBack: () => _closeSettings(context),
            accent: accent,
            trailing: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () async {
                  await Clipboard.setData(ClipboardData(text: state.backupText()));
                  if (context.mounted) toast(context, 'Settings backup copied to clipboard.');
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Text('Backup', style: TextStyle(fontSize: 17, color: lighter(accent))),
                ),
              ),
            ),
            children: [
              // 1. THE APP, like the account row at the top of Apple's own settings
              _group(
                [
                  InkWell(
                    onTap: () => _open(context, 'About', (BuildContext c) => _about(c)),
                    splashFactory: NoSplash.splashFactory,
                    highlightColor: Colors.white.withAlpha(20),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 14, 12),
                      child: Row(
                        children: [
                          Container(
                            width: 58,
                            height: 58,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(15),
                              gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [lighter(accent), darker(accent, 0.45)]),
                              boxShadow: [BoxShadow(color: accent.withAlpha(90), blurRadius: 14, offset: const Offset(0, 5))],
                            ),
                            child: const FaIcon(Fa.graphic_eq_rounded, size: 30, color: Colors.white),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('Athana Melody', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, letterSpacing: -0.3)),
                                const SizedBox(height: 2),
                                Text('Version $kVersion  ·  Lossless music player', style: TextStyle(fontSize: 13, color: Colors.white.withAlpha(120))),
                              ],
                            ),
                          ),
                          FaIcon(Fa.chevron_right_rounded, size: 22, color: Colors.white.withAlpha(70)),
                        ],
                      ),
                    ),
                  ),
                ],
                indent: 0,
              ),

              // 2. THE AUDIO ENGINE
              _groupHeader('Audio'),
              _group([
                _cell(
                  leading: _ico(const Color(0xFF34C759), Fa.speaker_rounded),
                  title: 'Output',
                  value: state.infoBp ? 'Bit-perfect' : (state.outLabel.isEmpty ? 'Phone speaker' : state.outLabel),
                  onTap: () => _open(context, 'Sound & effects', (BuildContext c) => _sound(c)),
                ),
                _cell(
                  leading: _ico(const Color(0xFFFF9F0A), Fa.equalizer_rounded),
                  title: 'Equaliser',
                  value: p.eqOn ? p.eqPreset : 'Off',
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (BuildContext _) => EqScreen(state: state))),
                ),
                _cell(
                  leading: _ico(const Color(0xFF0A84FF), Fa.volume_up_rounded),
                  title: 'Loudness normalisation',
                  chevron: false,
                  trailing: _toggle(p.rgOn, (bool v) => state.setNormOn(v)),
                  onTap: () => state.setNormOn(!p.rgOn),
                ),
                _cell(
                  leading: _ico(const Color(0xFFBF5AF2), Fa.analytics_rounded),
                  title: 'Analyse song',
                  value: p.hiresCheck ? 'Hi-Res on' : null,
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (BuildContext _) => AnalysisScreen(state: state))),
                ),
              ]),

              // 3. THEME
              _groupHeader('Theme'),
              _group([
                _cell(
                  leading: _ico(const Color(0xFFAF52DE), Fa.palette_rounded),
                  title: 'Accent colour',
                  chevron: false,
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < kAccents.length; i++)
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            p.accent = i;
                            state.savePrefs();
                          },
                          child: Padding(
                            padding: const EdgeInsets.only(left: 7),
                            child: Container(
                              width: 20,
                              height: 20,
                              decoration: BoxDecoration(
                                color: Color(kAccents[i]),
                                shape: BoxShape.circle,
                                border: Border.all(color: p.accent == i ? Colors.white : Colors.transparent, width: 2),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                  child: SizedBox(
                    width: double.infinity,
                    child: CupertinoSlidingSegmentedControl<String>(
                      groupValue: const ['ambient', 'aurora', 'minimal'].contains(p.bgMode) ? p.bgMode : 'ambient',
                      backgroundColor: const Color(0xFF2A2A31),
                      thumbColor: accent,
                      onValueChanged: (String? v) {
                        if (v == null) return;
                        p.bgMode = v;
                        state.savePrefs();
                      },
                      children: const {
                        'ambient': Padding(padding: EdgeInsets.symmetric(vertical: 6), child: Text('Ambient', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.white))),
                        'aurora': Padding(padding: EdgeInsets.symmetric(vertical: 6), child: Text('Aurora', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.white))),
                        'minimal': Padding(padding: EdgeInsets.symmetric(vertical: 6), child: Text('Minimal', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.white))),
                      },
                    ),
                  ),
                ),
              ]),

              // 4. LISTENING & SOUND
                  _groupHeader('Listening & Audio'),
                  _group([
                    _row(
                      context,
                      const Color(0xFFFF8A65),
                      Fa.play_circle_rounded,
                      'Playback',
                      'Skip step, previous, memory, sleep timer',
                      'Playback',
                          (BuildContext c) => _playback(c),
                      badge: '${p.skipSec}s skip',
                    ),
                    _row(
                      context,
                      const Color(0xFF7C8CFF),
                      Fa.tune_rounded,
                      'Sound & effects',
                      'Equalizer, loudness, bit-perfect USB DAC',
                      'Sound & effects',
                          (BuildContext c) => _sound(c),
                      badge: p.eqOn ? p.eqPreset : 'Bit-Perfect',
                    ),
                    _row(
                      context,
                      const Color(0xFF38BDF8),
                      Fa.cloud_download_rounded,
                      'Data & streaming',
                      'Audio quality, mobile network',
                      'Data & streaming',
                          (BuildContext c) => _streaming(c),
                      badge: netLabel,
                    ),
                  ]),

                  // 5. CUSTOMIZE & LIBRARY
                  _groupHeader('Customize & Library'),
                  _group([
                    _row(
                      context,
                      const Color(0xFF9D7CFF),
                      Fa.palette_rounded,
                      'Appearance',
                      'Theme color, background, custom wallpaper',
                      'Appearance',
                          (BuildContext c) => _look(c),
                      badge: kAccentNames[p.accent],
                    ),
                    _row(
                      context,
                      const Color(0xFF4DD0E1),
                      Fa.text_fields_rounded,
                      'Display',
                      'Text size, compact lists, format details',
                      'Display',
                          (BuildContext c) => _display(c),
                      badge: '${p.textScale}%',
                    ),
                    _row(
                      context,
                      const Color(0xFFFFB454),
                      Fa.speed_rounded,
                      'Performance',
                      'Smoothness, motion, focus mode',
                      'Performance',
                          (BuildContext c) => _perf(c),
                      badge: p.lite ? 'Lite' : '120Hz',
                    ),
                    _row(
                      context,
                      const Color(0xFFE85D88),
                      Fa.lyrics_rounded,
                      'Lyrics',
                      'Translation, romaji, size, alignment',
                      'Lyrics',
                          (BuildContext c) => _lyrics(c),
                      badge: p.lyrRo ? 'Romaji' : '${(p.lyrSize * 100).round()}%',
                    ),
                    _row(
                      context,
                      const Color(0xFF4F8CFF),
                      Fa.library_music_rounded,
                      'Music library',
                      'Linked folders, Google Drive, refresh, titles',
                      'Music library',
                          (BuildContext c) => _library(c),
                      badge: '${state.library.length} songs',
                    ),
                  ]),

                  // 6. CONTROL, PRIVACY & BACKUP
                  _groupHeader('Control & Data'),
                  _group([
                    _row(
                      context,
                      const Color(0xFFFFD166),
                      Fa.touch_app_rounded,
                      'Controls',
                      'Cover gestures, headphone buttons, keys',
                      'Controls',
                          (BuildContext c) => _controls(c),
                      badge: p.haptic ? 'Haptic' : null,
                    ),
                    _row(
                      context,
                      const Color(0xFF10B981),
                      Fa.shield_rounded,
                      'Privacy & online',
                      'Offline mode, lyrics lookup, translation',
                      'Privacy & online',
                          (BuildContext c) => _privacy(c),
                      badge: p.offline ? 'Offline' : 'Online',
                    ),
                    _row(
                      context,
                      const Color(0xFFB39DDB),
                      Fa.inventory_2_rounded,
                      'Backup & data',
                      'Copy, restore, reset, erase',
                      'Backup & data',
                          (BuildContext c) => _data(c),
                    ),
                  ]),

                  // 7. ABOUT
                  _groupHeader('About'),
                  _group([
                    _row(
                      context,
                      const Color(0xFF5BE3A8),
                      Fa.info_rounded,
                      'About Athana Melody',
                      'Version $kVersion, developer, open-source licences',
                      'About',
                          (BuildContext c) => _about(c),
                      badge: 'v$kVersion',
                    ),
                  ]),
            ],
          ),
        );
      },
    );
  }

  // ------------------------------------------------------------ building blocks
  // Rows for the pages: an iOS toggle, a value picker (an action sheet) or a segmented control, an icon row, a slider.
  Widget _switch(String title, String hint, bool value, ValueChanged<bool> onChanged) {
    return InkWell(
      onTap: () => onChanged(!value),
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.white.withAlpha(20),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500, letterSpacing: -0.2)),
                  if (hint.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(hint, style: TextStyle(fontSize: 12.5, height: 1.3, color: Colors.white.withAlpha(115))),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            _toggle(value, onChanged),
          ],
        ),
      ),
    );
  }

  Widget _choice<T extends Object>(String title, String hint, T value, Map<T, String> options, ValueChanged<T> onPick) {
    final accent = accentOf(state);
    final hintW = hint.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(hint, style: TextStyle(fontSize: 12.5, height: 1.3, color: Colors.white.withAlpha(115))),
          );
    final short = options.length <= 3 && options.values.every((String s) => s.length <= 9);
    if (short) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500, letterSpacing: -0.2)),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: CupertinoSlidingSegmentedControl<T>(
                groupValue: options.containsKey(value) ? value : null,
                backgroundColor: const Color(0xFF2A2A31),
                thumbColor: accent,
                onValueChanged: (T? v) {
                  if (v != null) onPick(v);
                },
                children: {
                  for (final e in options.entries)
                    e.key: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Text(e.value, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.white)),
                    ),
                },
              ),
            ),
            hintW,
          ],
        ),
      );
    }
    final cur = options[value] ?? '';
    return Builder(
      builder: (BuildContext ctx) => InkWell(
        splashFactory: NoSplash.splashFactory,
        highlightColor: Colors.white.withAlpha(20),
        onTap: () => showCupertinoModalPopup<void>(
          context: ctx,
          builder: (BuildContext sheet) => CupertinoActionSheet(
            title: Text(title),
            message: hint.isEmpty ? null : Text(hint),
            actions: [
              for (final e in options.entries)
                CupertinoActionSheetAction(
                  isDefaultAction: e.key == value,
                  onPressed: () {
                    Navigator.of(sheet).pop();
                    onPick(e.key);
                  },
                  child: Text(e.key == value ? '✓  ${e.value}' : e.value),
                ),
            ],
            cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.of(sheet).pop(), child: const Text('Cancel')),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 11, 12, 11),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500, letterSpacing: -0.2)),
                    if (hint.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text(hint, style: TextStyle(fontSize: 12.5, height: 1.3, color: Colors.white.withAlpha(115))),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 140),
                  child: Text(cur, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, color: lighter(accent))),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 2, top: 1),
                child: FaIcon(Fa.unfold_more_rounded, size: 19, color: Colors.white.withAlpha(90)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _action(FaIconData icon, Color color, String title, String sub, VoidCallback onTap) {
    return _cell(leading: _ico(color, icon), title: title, sub: sub, onTap: onTap);
  }

  Future<bool> _confirm(BuildContext context, String title, String body) async {
    final r = await showCupertinoDialog<bool>(
      context: context,
      builder: (BuildContext c) => CupertinoAlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.of(c).pop(false), child: const Text('Cancel')),
          CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.of(c).pop(true), child: const Text('Continue')),
        ],
      ),
    );
    return r == true;
  }

  // ------------------------------------------------------------ pages
  Widget _streaming(BuildContext context) {
    final p = state.prefs;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _choice<int>(
          'Audio quality',
          'Low saves data. High uses more data for better quality.',
          p.dataUsage,
          const {0: 'Low', 1: 'Normal', 2: 'High'},
              (int v) {
            p.dataUsage = v;
            state.savePrefs();
          },
        ),
        _choice<int>(
          'Mobile network',
          'Control how Athana handles streaming when you are not on Wi-Fi.',
          p.networkMode,
          const {0: 'Always allow', 1: 'Ask before using data', 2: 'Wi-Fi only'},
              (int v) {
            p.networkMode = v;
            state.savePrefs();
          },
        ),
      ],
    );
  }

  Widget _playback(BuildContext context) {
    final p = state.prefs;
    return Column(
      children: [
        _choice<int>(
          'Skip buttons jump',
          'How far the back and forward buttons move.',
          p.skipSec,
          const {5: '5 s', 10: '10 s', 15: '15 s', 30: '30 s'},
              (int v) {
            p.skipSec = v;
            state.savePrefs();
          },
        ),
        _choice<int>(
          'Previous button',
          'Past this point in a song, Previous starts the song over first.',
          p.prevRestart,
          const {0: 'Always previous', 3: 'Restart after 3 s', 5: 'After 5 s', 10: 'After 10 s'},
              (int v) {
            p.prevRestart = v;
            state.savePrefs();
          },
        ),
        _switch('Start playing after adding songs', 'When the queue was empty, the first song starts by itself.', p.autoplay, (bool v) {
          p.autoplay = v;
          state.savePrefs();
        }),
        _switch('Remember repeat mode', 'Keeps Repeat off, all or one for next time.', p.remRepeat, (bool v) {
          p.remRepeat = v;
          state.savePrefs();
        }),
        _switch('Remember shuffle', 'Opens with shuffle on if it was on when you left.', p.remShuffle, (bool v) {
          p.remShuffle = v;
          state.savePrefs();
        }),
        _choice<int>(
          'Sleep timer fade-out',
          'The music gets quieter for this long before it stops.',
          p.sleepFade,
          const {0: 'Stop at once', 5: '5 s', 10: '10 s', 20: '20 s', 30: '30 s'},
              (int v) {
            p.sleepFade = v;
            state.savePrefs();
          },
        ),
        _switch('Sleep timer waits for the song to end', 'When the timer runs out, the current song finishes first.', p.sleepFinish, (bool v) {
          p.sleepFinish = v;
          state.savePrefs();
        }),
      ],
    );
  }

  Widget _sound(BuildContext context) {
    final p = state.prefs;
    final st = state.normStatus;
    final status = !p.rgOn
        ? ''
        : st == 'measuring'
        ? 'Measuring this song…'
        : st == 'ready'
        ? 'Applied gain ${state.normGain >= 0 ? '+' : ''}${state.normGain.toStringAsFixed(1)} dB'
        : st == 'failed'
        ? 'Could not measure this song, it plays as it is'
        : 'Starts with the next song you play';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _action(Fa.graphic_eq_rounded, const Color(0xFFFFB74D), 'Analyse song', 'Spectrogram, real hi-res check, loudness, dynamic range', () {
          Navigator.of(context).push(MaterialPageRoute<void>(builder: (BuildContext _) => AnalysisScreen(state: state)));
        }),
        _switch(
          'Check Hi-Res songs',
          'When a Hi-Res song plays, Athana reads its header at once, then measures the whole song once in the background.',
          p.hiresCheck,
              (bool v) {
            p.hiresCheck = v;
            state.savePrefs();
            state.hiResRefresh();
          },
        ),
        _action(Fa.equalizer_rounded, const Color(0xFF7C8CFF), 'Equalizer', p.eqOn ? 'On · ${p.eqPreset}' : '10 bands, preamp and 37 presets', () {
          Navigator.of(context).push(MaterialPageRoute<void>(builder: (BuildContext _) => EqScreen(state: state)));
        }),
        _switch(
          'Different sound for each output',
          'Phone speaker, wired headphones and every Bluetooth device get their own equalizer and mixer profile.${state.outLabel.isEmpty ? '' : ' Now: ${state.outLabel}.'}',
          p.autoOut,
              (bool v) => state.setAutoOut(v),
        ),
        _EngineSwitch(
          field: 'out',
          build: (bool on, ValueChanged<bool> set, String st) => _switch(
            'Athana audio output',
            'Sends 24 and 32-bit songs to your phone at their full bit depth, straight from Athana. Applies the next time you open Athana.${st.isEmpty ? '' : '\n\n$st'}',
            on,
            set,
          ),
        ),
        _EngineSwitch(
          field: 'bp',
          build: (bool on, ValueChanged<bool> set, String st) => _switch(
            'Bit-perfect USB output (beta, Android 14+)',
            'For a USB DAC or USB headphone amp. Asks Android to skip its mixer, so the song reaches the DAC at its own sample rate.${st.isEmpty ? '' : '\n\n$st'}',
            on,
            set,
          ),
        ),
        _EngineSwitch(
          field: 'flac',
          build: (bool on, ValueChanged<bool> set, String st) => _switch(
            'Athana FLAC decoder',
            'Plays FLAC with Athana\'s own decoder instead of Android\'s. Applies the next time you open Athana.${st.isEmpty ? '' : '\n\n$st'}',
            on,
            set,
          ),
        ),
        const Divider(height: 24, indent: 20, endIndent: 20),
        _switch('Loudness normalisation', 'Plays every song at about the same loudness, so you do not reach for the volume.', p.rgOn, (bool v) => state.setNormOn(v)),
        if (p.rgOn) ...[
          _choice<int>(
            'Target',
            'Quiet keeps the most room, loud suits noisy places.',
            p.rgTarget,
            const {-23: '-23 LUFS · quiet', -18: '-18 LUFS · ReplayGain', -14: '-14 LUFS · loud'},
                (int v) => state.setNormTarget(v),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
            child: Text(status, style: TextStyle(fontSize: 13, color: Colors.white.withAlpha(128))),
          ),
        ],
      ],
    );
  }

  Widget _lyrics(BuildContext context) {
    final p = state.prefs;
    final accent = accentOf(state);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _choice<String>('Translate into', 'Lines are sent to Google Translate. Turn it off in Privacy & online.', p.trLang, kTrLangs, (String v) {
          p.trLang = v;
          state.savePrefs();
          state.lyr.languageChanged();
        }),
        _switch('Show translation', 'Puts the translation under each line.', p.lyrTr, (bool v) async {
          p.lyrTr = v;
          state.savePrefs();
          if (v) {
            final m = await state.lyr.translate();
            if (m != null && context.mounted) toast(context, m);
          }
        }),
        _switch('Show romaji', 'Japanese and Korean lines in Latin letters.', p.lyrRo, (bool v) async {
          p.lyrRo = v;
          state.savePrefs();
          if (v) {
            final m = await state.lyr.romanize();
            if (m != null && context.mounted) toast(context, m);
          }
        }),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
          child: Row(
            children: [
              Expanded(
                child: Text('LYRICS SIZE', style: TextStyle(fontSize: 11, letterSpacing: 3, fontWeight: FontWeight.w700, color: Colors.white.withAlpha(112))),
              ),
              Text('${(p.lyrSize * 100).round()}%', style: TextStyle(fontWeight: FontWeight.w700, color: lighter(accent))),
            ],
          ),
        ),
        Slider(
          value: p.lyrSize,
          min: 0.8,
          max: 1.6,
          divisions: 16,
          onChanged: (double v) {
            p.lyrSize = v;
            state.savePrefs();
          },
        ),
        _choice<bool>('Alignment', '', p.lyrCenter, const {true: 'Center', false: 'Left'}, (bool v) {
          p.lyrCenter = v;
          state.savePrefs();
        }),
        _switch('Soften lines that are not playing', 'Lines far from the singing one fade a little.', p.lyrSoft, (bool v) {
          p.lyrSoft = v;
          state.savePrefs();
        }),
        _switch('Find lyrics automatically', 'When a song has no lyrics, Athana looks them up on lrclib.net by itself.', p.lrcAuto, (bool v) {
          p.lrcAuto = v;
          state.savePrefs();
        }),
      ],
    );
  }

  Widget _privacy(BuildContext context) {
    final p = state.prefs;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _switch('Offline mode', 'Blocks every online feature below, including YouTube Music.', p.offline, (bool v) {
          p.offline = v;
          state.savePrefs();
        }),
        _switch('Look up lyrics online', 'Sends the song title, artist, album and length to lrclib.net.', p.netLyrics, (bool v) {
          p.netLyrics = v;
          state.savePrefs();
        }),
        _switch('Find covers and tags online', 'When you tap Find cover and tags online, the song title and artist are sent to musicbrainz.org.', p.netTags, (bool v) {
          p.netTags = v;
          state.savePrefs();
        }),
        _switch('Check for updates', 'Asks GitHub once a day whether a newer Athana exists.', p.netUpdates, (bool v) {
          p.netUpdates = v;
          state.savePrefs();
        }),
        _switch('Translate lyrics online', 'Sends the lyric lines to Google Translate to translate them.', p.netTranslate, (bool v) {
          p.netTranslate = v;
          state.savePrefs();
        }),
      ],
    );
  }

  Widget _slider(String title, String value, double v, double min, double max, int divisions, ValueChanged<double> onChanged) {
    final accent = accentOf(state);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500, letterSpacing: -0.2))),
              Text(value, style: TextStyle(fontSize: 15, color: Colors.white.withAlpha(125))),
            ],
          ),
          Builder(
            builder: (BuildContext ctx) => SliderTheme(
              data: SliderTheme.of(ctx).copyWith(
                trackHeight: 4,
                activeTrackColor: accent,
                inactiveTrackColor: Colors.white.withAlpha(36),
                thumbColor: Colors.white,
                overlayColor: accent.withAlpha(30),
                tickMarkShape: SliderTickMarkShape.noTickMark,
              ),
              child: Slider(value: v, min: min, max: max, divisions: divisions, onChanged: onChanged),
            ),
          ),
        ],
      ),
    );
  }

  Widget _look(BuildContext context) {
    final p = state.prefs;
    final hasWall = p.wallPath.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionLabel('Theme color'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Wrap(
            spacing: 14,
            runSpacing: 10,
            children: [
              for (var i = 0; i < kAccents.length; i++)
                GestureDetector(
                  onTap: () {
                    p.accent = i;
                    state.savePrefs();
                  },
                  child: Tooltip(
                    message: kAccentNames[i],
                    child: Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: Color(kAccents[i]),
                        shape: BoxShape.circle,
                        border: Border.all(color: p.accent == i ? Colors.white : Colors.transparent, width: 3),
                      ),
                      child: p.accent == i ? const FaIcon(Fa.check_rounded, color: Colors.black, size: 18) : null,
                    ),
                  ),
                ),
            ],
          ),
        ),
        _choice<String>(
          'Background',
          hasWall ? 'Your wallpaper is shown instead.' : 'Ambient: soft glows. Aurora: slowly moving glows. Minimal: plain dark.',
          p.bgMode,
          const {'ambient': 'Ambient', 'aurora': 'Aurora', 'minimal': 'Minimal'},
              (String v) {
            p.bgMode = v;
            state.savePrefs();
          },
        ),
        _slider('Glow', '${p.glow}%', p.glow.toDouble(), 0, 100, 20, (double v) {
          p.glow = v.round();
          state.savePrefs();
        }),
        const SectionLabel('Wallpaper'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () async {
                    final m = await state.pickWallpaper();
                    if (m != null && context.mounted) toast(context, m);
                  },
                  icon: const FaIcon(Fa.image_outlined, size: 18),
                  label: Text(hasWall ? 'Change image' : 'Choose image'),
                ),
              ),
              if (hasWall) ...[
                const SizedBox(width: 10),
                OutlinedButton(
                  onPressed: () {
                    state.removeWallpaper();
                    toast(context, 'Wallpaper removed');
                  },
                  child: const Text('Remove'),
                ),
              ],
            ],
          ),
        ),
        if (hasWall) ...[
          _slider('Blur', '${p.wallBlur}', p.wallBlur.toDouble(), 0, 40, 40, (double v) {
            p.wallBlur = v.round();
            state.savePrefs();
          }),
          _slider('Dim', '${p.wallDim}%', p.wallDim.toDouble(), 0, 90, 18, (double v) {
            p.wallDim = v.round();
            state.savePrefs();
          }),
        ],
      ],
    );
  }

  Widget _perf(BuildContext context) {
    final p = state.prefs;
    return Column(
      children: [
        _switch('Performance mode', 'Turns off live blur and the moving glow so playback and scrolling stay smooth on slower phones.', p.lite, (bool v) {
          p.lite = v;
          state.savePrefs();
        }),
        _switch('Reduce animations', 'Calmer motion: no spinning cover, sliding titles or fade-ins.', p.calm, (bool v) {
          p.calm = v;
          state.savePrefs();
        }),
        _switch('Focus mode', 'Hides everything on the Playing screen except the music.', p.focus, (bool v) {
          p.focus = v;
          state.savePrefs();
          if (v) kTab.value = 1;
        }),
      ],
    );
  }

  Widget _display(BuildContext context) {
    final p = state.prefs;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionLabel('Text and interface size'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              Expanded(
                child: Slider(
                  value: p.textScale.toDouble(),
                  min: 85,
                  max: 130,
                  divisions: 9,
                  label: '${p.textScale}%',
                  onChanged: (double v) {
                    p.textScale = v.round();
                    state.savePrefs();
                  },
                ),
              ),
              SizedBox(width: 52, child: Text('${p.textScale}%')),
            ],
          ),
        ),
        _switch('Compact song lists', 'Smaller covers and one line per song.', p.compact, (bool v) {
          p.compact = v;
          state.savePrefs();
        }),
        _switch('Show format details', 'Length and file type under each song.', p.showMeta, (bool v) {
          p.showMeta = v;
          state.savePrefs();
        }),
      ],
    );
  }

  Widget _library(BuildContext context) {
    final p = state.prefs;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The streaming sign-in lives at the very top of this page, always
        // visible: buried under the linked folders and the other Drive
        // settings (where it sat at first) it was too hard to find.
        const SectionLabel('Google Drive streaming'),
        StatefulBuilder(builder: (BuildContext c, StateSetter set) {
          final on = DriveStream.signedIn;
          return _action(
            Fa.play_circle_rounded,
            const Color(0xFF7EB6FF),
            on ? 'Streaming from Drive' : 'Connect Google for streaming',
            on
                ? 'Connected as ${DriveStream.email}. Tap to disconnect.'
                : 'Sign in once, then Drive songs stream instead of downloading first. Needs the Drive API set up in Google Cloud.',
            () async {
              if (on) {
                await DriveStream.disconnect();
              } else {
                final ok = await DriveStream.connect();
                if (!ok && c.mounted) toast(c, 'Google sign-in did not complete');
              }
              set(() {});
            },
          );
        }),
        if (DriveStream.signedIn)
          _switch(
            'Stream Drive songs',
            'Play Drive songs over the internet with byte ranges, like a streaming app. Turn off to download them first, as before.',
            p.driveStream,
            (bool v) {
              p.driveStream = v;
              state.savePrefs();
            },
          ),
        const SectionLabel('Library'),
        _action(Fa.create_new_folder_outlined, const Color(0xFF4FC3F7), 'Link a music folder', 'Athana remembers it, so new songs only need Refresh.', () async => toast(context, await state.addFolder())),
        _action(Fa.add_to_drive_rounded, const Color(0xFF66BB6A), 'Add music from Google Drive', 'Pick a Drive folder\'s songs with Select all.', () => addFromDrive(context, state)),
        _action(Fa.audio_file_outlined, const Color(0xFF4FC3F7), 'Pick songs', 'Add a few files from your phone.', () async => toast(context, await state.addFiles())),
        _action(Fa.refresh_rounded, const Color(0xFF4FC3F7), 'Refresh library', 'Looks for songs added to your linked folders and to Google Drive.', () async => toast(context, await state.refreshLibrary())),
        _switch('Refresh when Athana opens', 'Looks for new songs in your linked folders a few seconds after Athana opens.', p.autoRefresh, (bool v) {
          p.autoRefresh = v;
          state.savePrefs();
          if (v) state.quietRefresh(force: true);
        }),
        _switch('Tidy song titles', 'Removes track numbers like "01 -" from file names.', p.cleanNum, (bool v) {
          p.cleanNum = v;
          state.savePrefs();
        }),
        const SectionLabel('Linked folders'),
        if (state.folders.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Text('None yet.', style: TextStyle(color: Colors.white.withAlpha(120))),
          ),
        FutureBuilder<_StrSet>(
          future: Native.treeAccess().catchError((Object _) => <String>{}),
          builder: (BuildContext c, AsyncSnapshot<_StrSet> snap) {
            final ok = snap.data;
            return Column(
              children: [
                for (final f in state.folders)
                  Builder(
                    builder: (BuildContext c) {
                      final cloud = f.uri.contains('docs.storage');
                      final lost = ok != null && !ok.contains(f.uri);
                      final n = state.library.where((t) => t.tree == f.uri).length;
                      return ListTile(
                        leading: FaIcon(cloud ? Fa.add_to_drive_rounded : Fa.folder_rounded, color: cloud ? const Color(0xFF66BB6A) : null),
                        title: Text(f.name),
                        subtitle: Text(
                          lost ? '$n songs · Android forgot this folder' : '$n songs${cloud ? ' · Google Drive' : ''}',
                          style: TextStyle(color: lost ? const Color(0xFFFFB74D) : null),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (lost)
                              TextButton(
                                onPressed: () async => toast(context, await state.addFolder(drive: cloud)),
                                child: const Text('Reconnect'),
                              ),
                            IconButton(
                              tooltip: 'Unlink',
                              icon: const FaIcon(Fa.link_off_rounded),
                              onPressed: () async {
                                if (await _confirm(context, 'Unlink ${f.name}?', 'Its songs leave your library. The files themselves are not touched.')) {
                                  await state.removeFolder(f);
                                }
                              },
                            ),
                          ],
                        ),
                      );
                    },
                  ),
              ],
            );
          },
        ),
        if (state.library.any((t) => t.cloud)) ...[
          const SectionLabel('Google Drive'),
          FutureBuilder<_DrivePair>(
            future: state.driveCounts(),
            builder: (BuildContext c, AsyncSnapshot<_DrivePair> snap) {
              final d = snap.data;
              final txt = d == null
                  ? 'Opens the picker in your Drive folder.'
                  : '${d.$1} Drive songs${d.$2 > 0 ? ' · ${d.$2} need reconnecting.' : ' · all linked.'}';
              return _action(Fa.sync_rounded, const Color(0xFF66BB6A), 'Sync Drive folder', txt, () => addFromDrive(context, state, sync: true));
            },
          ),
          const SectionLabel('Offline copies of Drive songs'),
          _choice<String>(
            'Save Drive songs on this phone',
            'Choose how Drive songs are cached offline.',
            p.offlineMode,
            const {'played': 'Songs I play', 'all': 'Save all', 'off': 'Don\'t save'},
                (String v) => state.setOfflineMode(v),
          ),
          if (p.offlineMode == 'played')
            _choice<int>(
              'Storage limit',
              'When the limit is reached, the songs you played longest ago are removed from the phone.',
              p.offlineLimitGb,
              const {1: '1 GB', 3: '3 GB', 5: '5 GB', 10: '10 GB', 20: '20 GB', 0: 'No limit'},
                  (int v) {
                p.offlineLimitGb = v;
                state.savePrefs();
                state.offlineTrim();
              },
            ),
          if (p.offlineMode != 'all')
            _switch(
              'Get the next song ready',
              'Pre-fetches the next Drive song in queue so Next starts immediately.',
              p.warmNext,
                  (bool v) {
                p.warmNext = v;
                state.savePrefs();
                state.warmRefresh();
              },
            ),
          _switch(
            'Only on Wi-Fi',
            'Waits for Wi-Fi so mobile data is not used for background caching.',
            p.offlineWifi,
                (bool v) {
              p.offlineWifi = v;
              state.savePrefs();
              state.warmRefresh();
              if (p.offlineMode == 'all') {
                state.offlineSync();
              } else {
                state.offlineResume();
              }
            },
          ),
        ],
      ],
    );
  }

  static const _StrMap _hsActs = {
    'playpause': 'Play / pause',
    'next': 'Next song',
    'prev': 'Previous song',
    'skipback': 'Skip back',
    'skipfwd': 'Skip forward',
    'off': 'Nothing',
  };

  Widget _controls(BuildContext context) {
    final p = state.prefs;
    void save() => state.savePrefs();
    return Column(
      children: [
        const SectionLabel('Cover gestures'),
        _switch('Swipe the cover to change song', 'Swipe left for next, right for previous on the Playing tab.', p.swipe, (bool v) {
          p.swipe = v;
          save();
        }),
        if (p.swipe)
          _switch('Reverse the swipe', 'Swipe right for next, left for previous.', p.swipeRev, (bool v) {
            p.swipeRev = v;
            save();
          }),
        _choice<String>(
          'Double-tap the cover',
          'Two quick taps on the cover.',
          p.dblTap,
          const {'off': 'Off', 'playpause': 'Play / pause', 'next': 'Next song', 'prev': 'Previous song'},
              (String v) {
            p.dblTap = v;
            save();
          },
        ),
        _choice<String>(
          'Press and hold the cover',
          'Hold your finger on the cover for a moment.',
          p.lpress,
          const {'off': 'Off', 'more': 'More options', 'signal': 'Signal path', 'lyrics': 'Lyrics'},
              (String v) {
            p.lpress = v;
            save();
          },
        ),
        const SectionLabel('Buttons and screen'),
        _choice<int>(
          'Skip step',
          'How far the seek buttons jump.',
          p.skipSec,
          const {5: '5 s', 10: '10 s', 15: '15 s', 30: '30 s'},
              (int v) {
            p.skipSec = v;
            save();
          },
        ),
        _switch('Vibrate on tap', 'A tiny buzz when you press player buttons.', p.haptic, (bool v) {
          p.haptic = v;
          save();
          if (v) HapticFeedback.selectionClick();
        }),
        _switch('Show time remaining', 'The right-hand time counts down.', p.remain, (bool v) {
          p.remain = v;
          save();
        }),
        _switch('Keep the screen on while playing', 'The screen stops going to sleep during playback.', p.awake, (bool v) {
          p.awake = v;
          save();
        }),
        const SectionLabel('Wired headphones'),
        _choice<String>('Press once', '', p.hs1, _hsActs, (String v) {
          p.hs1 = v;
          save();
        }),
        _choice<String>('Press twice', '', p.hs2, _hsActs, (String v) {
          p.hs2 = v;
          save();
        }),
        _choice<String>('Press three times', '', p.hs3, _hsActs, (String v) {
          p.hs3 = v;
          save();
        }),
        _switch('Pause when unplugged', 'Music stops the moment the cable comes out.', p.unplugPause, (bool v) {
          p.unplugPause = v;
          save();
        }),
        _switch('Play when plugged in', 'Resume the song as soon as you plug your headphones in.', p.plugPlay, (bool v) {
          p.plugPlay = v;
          save();
        }),
      ],
    );
  }

  Widget _data(BuildContext context) {
    return Column(
      children: [
        _action(Fa.copy_rounded, const Color(0xFFB39DDB), 'Copy backup', 'Your options as text. Paste it somewhere safe.', () async {
          await Clipboard.setData(ClipboardData(text: state.backupText()));
          if (context.mounted) toast(context, 'Backup copied.');
        }),
        _action(Fa.paste_rounded, const Color(0xFFB39DDB), 'Restore from clipboard', 'Copy a backup first, then tap here.', () async {
          final d = await Clipboard.getData('text/plain');
          final ok = d?.text != null && state.restoreBackup(d!.text!);
          if (context.mounted) toast(context, ok ? 'Options restored.' : 'The clipboard has no Athana backup.');
        }),
        _action(Fa.upload_file_rounded, const Color(0xFF4FC3F7), 'Back up saved lyrics', 'Saves every lyric you pasted or found in one file.', () async {
          final n = state.lyr.savedCount();
          if (n == 0) {
            toast(context, 'There are no saved lyrics yet.');
            return;
          }
          final ok = await Native.saveText('athana-lyrics.json', state.lyr.exportSaved());
          if (context.mounted && ok) toast(context, 'Saved $n items.');
        }),
        _action(Fa.download_rounded, const Color(0xFF4FC3F7), 'Restore saved lyrics', 'Loads a backup made by Athana.', () async {
          final text = await Native.pickText(big: true);
          if (text == null) return;
          final n = state.lyr.importSaved(text);
          await state.lyr.load(state.current);
          if (context.mounted) toast(context, n < 0 ? 'That file is not an Athana lyrics backup.' : 'Restored $n items.');
        }),
        _action(Fa.lyrics_outlined, const Color(0xFF4FC3F7), 'Clear saved lyrics', 'Removes lyrics you pasted or found online.', () async {
          if (await _confirm(context, 'Clear saved lyrics?', 'Pasted and downloaded lyrics are removed from this phone.')) {
            final n = state.lyr.clearSaved();
            await state.lyr.load(state.current);
            if (context.mounted) toast(context, 'Cleared $n saved items');
          }
        }),
        _action(Fa.tune_rounded, const Color(0xFFFFB454), 'Reset options', 'Puts every option back to its default. Your library stays.', () async {
          if (await _confirm(context, 'Reset options?', 'Theme, playback and control options go back to default.')) state.resetOptions();
        }),
        _action(Fa.delete_forever_rounded, const Color(0xFFFF6B6B), 'Erase everything', 'Library, linked folders and options on this phone.', () async {
          if (await _confirm(context, 'Erase everything?', 'Athana forgets your library, folders and options.')) await state.eraseEverything();
        }),
      ],
    );
  }

  Future<void> _link(BuildContext context, String url) async {
    final ok = await Native.openUrl(url);
    if (!ok && context.mounted) toast(context, 'Could not open the link. It is: $url');
  }

  Widget _devIcon() => Container(
    color: const Color(0xFF5BE3A8).withAlpha(56),
    child: const FaIcon(Fa.code_rounded, color: Color(0xFF5BE3A8)),
  );

  Widget _aboutTitle(String text) => Padding(
    padding: const EdgeInsets.only(top: 22, bottom: 6),
    child: Text(text, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
  );

  Widget _aboutText(String text) => Text(text, style: TextStyle(fontSize: 14, height: 1.45, color: Colors.white.withAlpha(215)));

  Widget _about(BuildContext context) {
    const dev = 'Kanatahiroshi25';
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Athana Melody', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text('Version $kVersion', style: TextStyle(color: Colors.white.withAlpha(140))),
          const SizedBox(height: 16),
          _aboutText('A music player for every kind of song file: MP3, AAC, M4A, OGG, Opus, FLAC, WAV, AIFF and more.'),
          _aboutTitle('Developer'),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF12121A),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: Colors.white.withAlpha(20)),
            ),
            child: Row(
              children: [
                ClipOval(
                  child: SizedBox(
                    width: 56,
                    height: 56,
                    child: Image.network(
                      'https://github.com/$dev.png?size=160',
                      fit: BoxFit.cover,
                      errorBuilder: (BuildContext c, Object e, StackTrace? st) => _devIcon(),
                      loadingBuilder: (BuildContext c, Widget child, ImageChunkEvent? p) => p == null ? child : _devIcon(),
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(dev, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 2),
                      Text('Developer of Athana Melody', style: TextStyle(fontSize: 13, color: Colors.white.withAlpha(140))),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (kSupportLinks.isNotEmpty) ...<Widget>[
            _aboutTitle('Support Athana'),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: <Color>[const Color(0xFFFF2D55).withAlpha(46), const Color(0xFF12121A)],
                ),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFFFF2D55).withAlpha(70)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      const FaIcon(Fa.favorite_rounded, color: Color(0xFFFF2D55), size: 18),
                      const SizedBox(width: 10),
                      const Expanded(child: Text('Keep Athana free', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800))),
                    ],
                  ),
                  const SizedBox(height: 8),
                  _aboutText('Athana has no ads and no tracking, and it is made by one person. If it is useful to you, you can chip in. It is never required, and nothing is locked.'),
                  const SizedBox(height: 14),
                  for (final MapEntry<String, String> l in kSupportLinks) ...<Widget>[
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: const Color(0xFFFF2D55), foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 13)),
                        onPressed: () => _link(context, l.value),
                        icon: const FaIcon(Fa.favorite_rounded, size: 16),
                        label: Text('Support on ${l.key}', style: const TextStyle(fontWeight: FontWeight.w700)),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  Text('Opens your browser. Nothing is sent from the app.', style: TextStyle(fontSize: 12, color: Colors.white.withAlpha(120))),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          OutlinedButton.icon(onPressed: () => _link(context, 'https://github.com/$dev'), icon: const FaIcon(Fa.person_outline_rounded), label: const Text('GitHub profile')),
          const SizedBox(height: 8),
          OutlinedButton.icon(onPressed: () => _link(context, 'https://github.com/$kRepo'), icon: const FaIcon(Fa.code_rounded), label: const Text('Source and releases')),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () async {
              final m = await checkForUpdate(context, state, manual: true);
              if (m != null && context.mounted) toast(context, m);
            },
            icon: const FaIcon(Fa.system_update_rounded),
            label: const Text('Check for updates'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(onPressed: () => showWhatsNew(context, state), icon: const FaIcon(Fa.new_releases_outlined), label: const Text('What\'s new')),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => showLicensePage(context: context, applicationName: 'Athana Melody', applicationVersion: kVersion),
            icon: const FaIcon(Fa.description_outlined),
            label: const Text('Open-source licences'),
          ),
          _aboutTitle('Where things come from'),
          _creditRow(Fa.lyrics_rounded, 'Lyrics', 'Read from your song file first. When missing, searched on lrclib.net, NetEase, QQ Music and more.'),
          _creditRow(Fa.travel_explore_rounded, 'Tags and covers', 'Matched with MusicBrainz and the Cover Art Archive when you ask Athana to fix a song.'),
          _creditRow(Fa.music_note_rounded, 'Audio', 'Played and decoded on your device. Files are never uploaded.'),
          _aboutTitle('Privacy'),
          _creditRow(Fa.shield_rounded, 'No ads, no tracking', 'Athana has no account of its own. Google sign-in is optional, only for Drive streaming. Online lookups only send what is needed (title, artist, album, length) and you can switch them off in Settings.'),
          const SizedBox(height: 22),
          Center(
            child: Text(
              'Free and open source under the GNU General Public License v3 (GPL-3.0).',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, height: 1.4, color: Colors.white.withAlpha(120)),
            ),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Widget _creditRow(FaIconData icon, String title, String body) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(padding: const EdgeInsets.only(top: 2), child: FaIcon(icon, size: 15, color: Colors.white.withAlpha(150))),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(body, style: TextStyle(fontSize: 13, height: 1.4, color: Colors.white.withAlpha(150))),
            ],
          ),
        ),
      ],
    ),
  );
}

class _EngineSwitch extends StatefulWidget {
  final String field;
  final Widget Function(bool value, ValueChanged<bool> onChanged, String status) build;
  const _EngineSwitch({required this.field, required this.build});

  @override
  State<_EngineSwitch> createState() => _EngineSwitchState();
}

class _EngineSwitchState extends State<_EngineSwitch> {
  bool _on = false;
  _JsonMap _m = <String, dynamic>{};
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final m = await Native.engineInfo();
      if (mounted) {
        setState(() {
          _m = m;
          _on = m[widget.field] == true;
        });
      }
    } catch (_) {}
  }

  String _status() {
    final m = _m;
    if (m.isEmpty) return '';
    if (widget.field == 'bp') {
      if (m['bp'] != true) return '';
      if (m['out'] != true) return 'Status: needs Athana audio output switched on too.';
      if (m['sOut'] != true) return 'Status: needs Athana audio output, which starts after you close Athana completely and open it again.';
      if (m['bpOn'] == true) return 'Status: in use. The song reaches the USB DAC untouched.';
      final note = (m['bpNote'] ?? '').toString();
      return note.isEmpty ? 'Status: ready. It starts with the next song you play.' : 'Status: not in use, $note.';
    }
    final flac = widget.field == 'flac';
    final on = m[widget.field] == true;
    if (!on && m['guard'] == true) return 'Status: Athana switched this off by itself because it kept giving errors.';
    final started = m[flac ? 'sFlac' : 'sOut'] == true;
    if (on != started) {
      return on
          ? 'Status: switched on, but not started yet. Close Athana completely, then open it again.'
          : 'Status: switched off. It stops after you close Athana completely and open it again.';
    }
    if (!on) return '';
    if (m[flac ? 'active' : 'outActive'] == true) return 'Status: running for the song that is playing.';
    final note = (m[flac ? 'flacNote' : 'outNote'] ?? '').toString();
    return note.isEmpty ? 'Status: ready. It starts with the next song you play.' : 'Status: not used for this song, $note.';
  }

  Future<void> _set(bool v) async {
    setState(() => _on = v);
    try {
      await (widget.field == 'out' ? Native.engineSet(out: v) : widget.field == 'bp' ? Native.engineSet(bp: v) : Native.engineSet(flac: v));
    } catch (_) {}
    unawaited(_load());
    if (!mounted) return;
    toast(context, 'Saved. Close and reopen Athana for engine changes to take effect.');
  }

  @override
  Widget build(BuildContext context) => widget.build(_on, _set, _status());
}

const Color _kCell = Color(0xFF17171D); // the card colour of a grouped list

/// A page with a large title that shrinks into a small centred one in the top bar as you scroll, like iOS.
class _LargeTitlePage extends StatefulWidget {
  final String title;
  final String backLabel;
  final VoidCallback onBack;
  final Color accent;
  final Widget? trailing;
  final List<Widget> children;
  const _LargeTitlePage({
    required this.title,
    required this.backLabel,
    required this.onBack,
    required this.accent,
    required this.children,
    this.trailing,
  });

  @override
  State<_LargeTitlePage> createState() => _LargeTitlePageState();
}

class _LargeTitlePageState extends State<_LargeTitlePage> {
  final ScrollController _sc = ScrollController();
  double _o = 0; // 0 = big title showing, 1 = it has scrolled away

  @override
  void initState() {
    super.initState();
    _sc.addListener(_scrolled);
  }

  void _scrolled() {
    final double v = _sc.hasClients ? (_sc.offset / 38.0).clamp(0.0, 1.0).toDouble() : 0.0;
    if ((v - _o).abs() > 0.02 || (v == 0 && _o != 0) || (v == 1 && _o != 1)) setState(() => _o = v);
  }

  @override
  void dispose() {
    _sc.removeListener(_scrolled);
    _sc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const base = Color(0xFF08080C);
    final link = lighter(widget.accent);
    return Stack(
      children: [
        Positioned.fill(
          child: ListView(
            controller: _sc,
            padding: EdgeInsets.only(top: 46, bottom: 40 + MediaQuery.of(context).padding.bottom),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 2, 20, 10),
                child: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 34, height: 1.15, fontWeight: FontWeight.w800, letterSpacing: -1.0)),
              ),
              ...widget.children,
            ],
          ),
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: base.withAlpha((_o * 242).round()),
              border: Border(bottom: BorderSide(color: Colors.white.withAlpha((_o * 28).round()), width: 0.5)),
            ),
            child: SizedBox(
              height: 46,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Opacity(
                    opacity: _o,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 110),
                      child: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: widget.onBack,
                        splashFactory: NoSplash.splashFactory,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(6, 8, 14, 8),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              FaIcon(Fa.chevron_left_rounded, size: 32, color: link),
                              Text(widget.backLabel, style: TextStyle(fontSize: 17, color: link)),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (widget.trailing != null) Align(alignment: Alignment.centerRight, child: widget.trailing),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
