// All app icons come from Font Awesome. Each line maps a name used in the app to a Font Awesome icon.
// If a Font Awesome name ever fails to compile, fix only that one line here.
// ignore_for_file: constant_identifier_names
import 'package:flutter/widgets.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart' hide FaIcon;
import 'package:font_awesome_flutter/font_awesome_flutter.dart' as pkg show FaIcon;

export 'package:font_awesome_flutter/font_awesome_flutter.dart' show FaIconData;

/// Draws a Font Awesome icon exactly like Flutter's Icon does: in a square box, centred.
/// (The package's own FaIcon has no box, so inside a fixed-size button it sat in the top-left corner.)
class FaIcon extends StatelessWidget {
  final FaIconData? icon;
  final double? size;
  final Color? color;
  const FaIcon(this.icon, {super.key, this.size, this.color});

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    final double sz = size ?? theme.size ?? 24.0;
    final Color? col = color ?? theme.color;
    return SizedBox(
      width: sz,
      height: sz,
      child: OverflowBox(
        minWidth: 0, // without these two the tight size of a button is forced on the icon and it sticks to the top-left
        minHeight: 0,
        maxWidth: double.infinity,
        maxHeight: double.infinity,
        child: pkg.FaIcon(icon, size: sz, color: col),
      ),
    );
  }
}

class Fa {
  Fa._();
  static const FaIconData abc_rounded = FontAwesomeIcons.font;
  static const FaIconData add_rounded = FontAwesomeIcons.plus;
  static const FaIconData add_to_drive_rounded = FontAwesomeIcons.googleDrive;
  static const FaIconData album_rounded = FontAwesomeIcons.compactDisc;
  static const FaIconData all_inclusive_rounded = FontAwesomeIcons.infinity;
  static const FaIconData analytics_outlined = FontAwesomeIcons.chartLine;
  static const FaIconData analytics_rounded = FontAwesomeIcons.chartLine;
  static const FaIconData arrow_back_rounded = FontAwesomeIcons.arrowLeft;
  static const FaIconData arrow_drop_down_rounded = FontAwesomeIcons.caretDown;
  static const FaIconData arrow_forward_rounded = FontAwesomeIcons.arrowRight;
  static const FaIconData audio_file_outlined = FontAwesomeIcons.fileAudio;
  static const FaIconData auto_awesome_rounded = FontAwesomeIcons.wandMagicSparkles;
  static const FaIconData auto_fix_high_rounded = FontAwesomeIcons.wandMagicSparkles;
  static const FaIconData bedtime_rounded = FontAwesomeIcons.solidMoon;
  static const FaIconData bolt_rounded = FontAwesomeIcons.bolt;
  static const FaIconData calendar_month_rounded = FontAwesomeIcons.calendarDays;
  static const FaIconData celebration_rounded = FontAwesomeIcons.cakeCandles;
  static const FaIconData center_focus_strong_rounded = FontAwesomeIcons.bullseye;
  static const FaIconData check_circle_rounded = FontAwesomeIcons.solidCircleCheck;
  static const FaIconData check_rounded = FontAwesomeIcons.check;
  static const FaIconData chevron_left_rounded = FontAwesomeIcons.chevronLeft;
  static const FaIconData chevron_right_rounded = FontAwesomeIcons.chevronRight;
  static const FaIconData chevron_up = FontAwesomeIcons.chevronUp;
  static const FaIconData circle_outlined = FontAwesomeIcons.circle;
  static const FaIconData close_rounded = FontAwesomeIcons.xmark;
  static const FaIconData cloud_download_rounded = FontAwesomeIcons.cloudArrowDown;
  static const FaIconData cloud_off_rounded = FontAwesomeIcons.cloud;
  static const FaIconData cloud_sync_outlined = FontAwesomeIcons.cloudArrowUp;
  static const FaIconData code_rounded = FontAwesomeIcons.code;
  static const FaIconData content_paste_rounded = FontAwesomeIcons.paste;
  static const FaIconData copy_rounded = FontAwesomeIcons.copy;
  static const FaIconData create_new_folder_outlined = FontAwesomeIcons.folderPlus;
  static const FaIconData delete_forever_rounded = FontAwesomeIcons.trash;
  static const FaIconData delete_outline = FontAwesomeIcons.trashCan;
  static const FaIconData delete_rounded = FontAwesomeIcons.solidTrashCan;
  static const FaIconData description_outlined = FontAwesomeIcons.fileLines;
  static const FaIconData directions_car_rounded = FontAwesomeIcons.car;
  static const FaIconData download_rounded = FontAwesomeIcons.download;
  static const FaIconData draw_rounded = FontAwesomeIcons.penNib;
  static const FaIconData edit_note_rounded = FontAwesomeIcons.penToSquare;
  static const FaIconData edit_outlined = FontAwesomeIcons.penToSquare;
  static const FaIconData equalizer_rounded = FontAwesomeIcons.chartSimple;
  static const FaIconData error_outline_rounded = FontAwesomeIcons.circleExclamation;
  static const FaIconData fast_forward_rounded = FontAwesomeIcons.forward;
  static const FaIconData fast_rewind_rounded = FontAwesomeIcons.backward;
  static const FaIconData favorite_rounded = FontAwesomeIcons.solidHeart;
  static const FaIconData fitness_center_rounded = FontAwesomeIcons.dumbbell;
  static const FaIconData folder_off_outlined = FontAwesomeIcons.folderMinus;
  static const FaIconData folder_open_rounded = FontAwesomeIcons.solidFolderOpen;
  static const FaIconData folder_rounded = FontAwesomeIcons.solidFolder;
  static const FaIconData format_align_left_rounded = FontAwesomeIcons.alignLeft;
  static const FaIconData format_list_bulleted_rounded = FontAwesomeIcons.listUl;
  static const FaIconData format_list_numbered_rounded = FontAwesomeIcons.listOl;
  static const FaIconData forward_10_rounded = FontAwesomeIcons.arrowRotateRight;
  static const FaIconData fullscreen_exit_rounded = FontAwesomeIcons.compress;
  static const FaIconData fullscreen_rounded = FontAwesomeIcons.expand;
  static const FaIconData graphic_eq_rounded = FontAwesomeIcons.waveSquare;
  static const FaIconData grid_view_outlined = FontAwesomeIcons.tableCellsLarge;
  static const FaIconData grid_view_rounded = FontAwesomeIcons.tableCellsLarge;
  static const FaIconData groups_rounded = FontAwesomeIcons.users;
  static const FaIconData headphones_outlined = FontAwesomeIcons.headphones;
  static const FaIconData headphones_rounded = FontAwesomeIcons.headphones;
  static const FaIconData history_rounded = FontAwesomeIcons.clockRotateLeft;
  static const FaIconData home_outlined = FontAwesomeIcons.house;
  static const FaIconData home_rounded = FontAwesomeIcons.house;
  static const FaIconData image_outlined = FontAwesomeIcons.image;
  static const FaIconData info_outline_rounded = FontAwesomeIcons.circleInfo;
  static const FaIconData info_rounded = FontAwesomeIcons.circleInfo;
  static const FaIconData inventory_2_rounded = FontAwesomeIcons.boxArchive;
  static const FaIconData keyboard_arrow_down_rounded = FontAwesomeIcons.chevronDown;
  static const FaIconData keyboard_double_arrow_left_rounded = FontAwesomeIcons.anglesLeft;
  static const FaIconData keyboard_double_arrow_right_rounded = FontAwesomeIcons.anglesRight;
  static const FaIconData language_rounded = FontAwesomeIcons.globe;
  static const FaIconData library_music_outlined = FontAwesomeIcons.recordVinyl;
  static const FaIconData library_music_rounded = FontAwesomeIcons.recordVinyl;
  static const FaIconData link_off_rounded = FontAwesomeIcons.linkSlash;
  static const FaIconData link_rounded = FontAwesomeIcons.link;
  static const FaIconData local_fire_department_rounded = FontAwesomeIcons.fire;
  static const FaIconData lyrics_outlined = FontAwesomeIcons.microphoneLines;
  static const FaIconData lyrics_rounded = FontAwesomeIcons.microphoneLines;
  static const FaIconData manage_search_rounded = FontAwesomeIcons.magnifyingGlass;
  static const FaIconData memory_rounded = FontAwesomeIcons.microchip;
  static const FaIconData mic_rounded = FontAwesomeIcons.microphone;
  static const FaIconData more_horiz_rounded = FontAwesomeIcons.ellipsis;
  static const FaIconData more_vert_rounded = FontAwesomeIcons.ellipsisVertical;
  static const FaIconData music_note_rounded = FontAwesomeIcons.music;
  static const FaIconData music_off_rounded = FontAwesomeIcons.music;
  static const FaIconData new_releases_outlined = FontAwesomeIcons.certificate;
  static const FaIconData north_west_rounded = FontAwesomeIcons.arrowUp;
  static const FaIconData notes_rounded = FontAwesomeIcons.alignLeft;
  static const FaIconData palette_rounded = FontAwesomeIcons.palette;
  static const FaIconData paste_rounded = FontAwesomeIcons.paste;
  static const FaIconData pause_rounded = FontAwesomeIcons.pause;
  static const FaIconData person_outline_rounded = FontAwesomeIcons.user;
  static const FaIconData play_arrow_rounded = FontAwesomeIcons.play;
  static const FaIconData play_circle_rounded = FontAwesomeIcons.solidCirclePlay;
  static const FaIconData playlist_add_check_rounded = FontAwesomeIcons.listCheck;
  static const FaIconData playlist_add_rounded = FontAwesomeIcons.circlePlus;
  static const FaIconData queue_music_rounded = FontAwesomeIcons.barsStaggered;
  static const FaIconData refresh_rounded = FontAwesomeIcons.arrowsRotate;
  static const FaIconData remove_rounded = FontAwesomeIcons.minus;
  static const FaIconData repeat_one_rounded = FontAwesomeIcons.rotate;
  static const FaIconData repeat_rounded = FontAwesomeIcons.repeat;
  static const FaIconData replay_10_rounded = FontAwesomeIcons.arrowRotateLeft;
  static const FaIconData restart_alt_rounded = FontAwesomeIcons.arrowRotateLeft;
  static const FaIconData route_rounded = FontAwesomeIcons.route;
  static const FaIconData schedule_rounded = FontAwesomeIcons.solidClock;
  static const FaIconData search_off_rounded = FontAwesomeIcons.magnifyingGlassMinus;
  static const FaIconData search_rounded = FontAwesomeIcons.magnifyingGlass;
  static const FaIconData settings_outlined = FontAwesomeIcons.gear;
  static const FaIconData settings_rounded = FontAwesomeIcons.gear;
  static const FaIconData shield_rounded = FontAwesomeIcons.shield;
  static const FaIconData shuffle_rounded = FontAwesomeIcons.shuffle;
  static const FaIconData signal_cellular_alt = FontAwesomeIcons.signal;
  static const FaIconData skip_next_rounded = FontAwesomeIcons.forwardStep;
  static const FaIconData skip_previous_rounded = FontAwesomeIcons.backwardStep;
  static const FaIconData smart_display_outlined = FontAwesomeIcons.youtube;
  static const FaIconData smart_display_rounded = FontAwesomeIcons.youtube;
  static const FaIconData spa_rounded = FontAwesomeIcons.spa;
  static const FaIconData speaker_rounded = FontAwesomeIcons.volumeHigh;
  static const FaIconData speed_rounded = FontAwesomeIcons.gaugeHigh;
  static const FaIconData spellcheck_rounded = FontAwesomeIcons.spellCheck;
  static const FaIconData sync_rounded = FontAwesomeIcons.rotate;
  static const FaIconData system_update_rounded = FontAwesomeIcons.circleArrowDown;
  static const FaIconData text_fields_rounded = FontAwesomeIcons.font;
  static const FaIconData timer_outlined = FontAwesomeIcons.stopwatch;
  static const FaIconData timer_rounded = FontAwesomeIcons.stopwatch;
  static const FaIconData touch_app_rounded = FontAwesomeIcons.handPointer;
  static const FaIconData translate_rounded = FontAwesomeIcons.language;
  static const FaIconData travel_explore_rounded = FontAwesomeIcons.earthAmericas;
  static const FaIconData tune_rounded = FontAwesomeIcons.sliders;
  static const FaIconData unfold_more_rounded = FontAwesomeIcons.upDown;
  static const FaIconData upload_file_rounded = FontAwesomeIcons.fileArrowUp;
  static const FaIconData verified_rounded = FontAwesomeIcons.certificate;
  static const FaIconData view_agenda_rounded = FontAwesomeIcons.tableList;
  static const FaIconData volume_mute_rounded = FontAwesomeIcons.volumeOff;
  static const FaIconData volume_off_rounded = FontAwesomeIcons.volumeXmark;
  static const FaIconData volume_up_rounded = FontAwesomeIcons.volumeHigh;
  static const FaIconData warning_amber_rounded = FontAwesomeIcons.triangleExclamation;
  static const FaIconData water_drop_rounded = FontAwesomeIcons.droplet;
  static const FaIconData wb_sunny_rounded = FontAwesomeIcons.solidSun;
  static const FaIconData wifi_tethering_rounded = FontAwesomeIcons.towerBroadcast;
}
