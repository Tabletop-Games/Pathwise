import 'package:material_ui/material_ui.dart';

/// Shared Material controls. Game objects keep their illustrated assets.
enum PathGlyph {
  average(Icons.av_timer_rounded),
  fastest(Icons.bolt_rounded),
  solved(Icons.check_circle_rounded),
  coin(Icons.toll_rounded),
  settings(Icons.settings_rounded),
  chart(Icons.bar_chart_rounded),
  map(Icons.map_rounded),
  hint(Icons.lightbulb_rounded),
  sound(Icons.volume_up_rounded),
  vibrate(Icons.vibration_rounded),
  bell(Icons.notifications_rounded),
  policy(Icons.description_rounded),
  help(Icons.help_rounded),
  privacy(Icons.shield_rounded),
  sign(Icons.signpost_rounded),
  visible(Icons.visibility_rounded),
  palette(Icons.palette_rounded),
  finish(Icons.flag_rounded),
  bug(Icons.bug_report_rounded),
  inbox(Icons.inbox_rounded),
  clock(Icons.schedule_rounded),
  lock(Icons.lock_rounded),
  unlock(Icons.lock_open_rounded),
  scenery(Icons.landscape_rounded),
  motion(Icons.air_rounded),
  tiles(Icons.grid_view_rounded),
  daylight(Icons.light_mode_rounded),
  moon(Icons.dark_mode_rounded),
  cloud(Icons.cloud_rounded),
  filter(Icons.filter_list_rounded),
  video(Icons.ondemand_video_rounded),
  route(Icons.route_rounded),
  location(Icons.my_location_rounded),
  party(Icons.celebration_rounded),
  medal(Icons.emoji_events_rounded),
  home(Icons.home_rounded),
  replay(Icons.replay_rounded),
  share(Icons.share_rounded),
  back(Icons.arrow_back_rounded),
  next(Icons.arrow_forward_rounded),
  down(Icons.arrow_downward_rounded),
  chevron(Icons.chevron_right_rounded),
  upChevron(Icons.expand_less_rounded),
  downChevron(Icons.expand_more_rounded),
  check(Icons.check_rounded),
  close(Icons.close_rounded),
  clear(Icons.backspace_rounded),
  play(Icons.play_arrow_rounded),
  stop(Icons.stop_rounded),
  undo(Icons.undo_rounded),
  selected(Icons.radio_button_checked_rounded),
  unselected(Icons.radio_button_unchecked_rounded),
  external(Icons.open_in_new_rounded),
  copy(Icons.content_copy_rounded),
  blocked(Icons.block_rounded),
  info(Icons.info_rounded),
  error(Icons.error_rounded),
  star(Icons.star_rounded),
  tag(Icons.tag_rounded),
  touch(Icons.touch_app_rounded),
  history(Icons.history_rounded),
  sync(Icons.sync_rounded),
  update(Icons.system_update_rounded),
  cloudOff(Icons.cloud_off_rounded),
  download(Icons.cloud_download_rounded),
  filtered(Icons.filter_alt_rounded);

  const PathGlyph(this.icon);
  final IconData icon;
}

class PathIcon extends StatelessWidget {
  const PathIcon(
    this.glyph, {
    this.size,
    this.color,
    this.semanticLabel,
    super.key,
  });
  final PathGlyph? glyph;
  final double? size;
  final Color? color;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final icon = Icon(
      glyph?.icon,
      size: size,
      color: color,
      semanticLabel: semanticLabel,
    );
    // The rounded chevrons have a generous built-in font margin. Use it
    // for more stroke coverage at small sizes without changing hit boxes.
    final side = size ?? IconTheme.of(context).size ?? 24;
    if (side <= 20 &&
        (glyph == PathGlyph.chevron ||
            glyph == PathGlyph.upChevron ||
            glyph == PathGlyph.downChevron)) {
      return Transform.scale(scale: 1.25, child: icon);
    }
    return icon;
  }
}
