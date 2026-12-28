import 'package:material_ui/material_ui.dart';

/// Illustrated objects and small, ink-drawn gestures share the same sizing,
/// semantics and directionality across toolbar, tile and button placements.
enum PathGlyph {
  average('assets/art/ui/run_average.webp'),
  fastest('assets/art/ui/run_fastest.webp'),
  solved('assets/art/ui/run_solved.webp'),
  coin('assets/art/ui/run_coin.webp'),
  settings('assets/art/ui/control_settings.webp'),
  chart('assets/art/ui/control_chart.webp'),
  map('assets/art/ui/control_map.webp'),
  hint('assets/art/ui/control_hint.webp'),
  sound('assets/art/ui/control_sound.webp'),
  vibrate('assets/art/ui/control_vibrate.webp'),
  bell('assets/art/ui/control_bell.webp'),
  policy('assets/art/ui/control_policy.webp'),
  help('assets/art/ui/control_help.webp'),
  privacy('assets/art/ui/control_privacy.webp'),
  sign('assets/art/ui/control_sign.webp'),
  visible('assets/art/ui/control_visible.webp'),
  palette('assets/art/ui/control_palette.webp'),
  finish('assets/art/ui/control_finish.webp'),
  bug('assets/art/ui/control_bug.webp'),
  inbox('assets/art/ui/control_inbox.webp'),
  clock('assets/art/ui/control_clock.webp'),
  lock('assets/art/ui/control_lock.webp'),
  unlock('assets/art/ui/control_unlock.webp'),
  cloud('assets/art/ui/control_cloud.webp'),
  filter('assets/art/ui/control_filter.webp'),
  video('assets/art/ui/control_video.webp'),
  route('assets/art/ui/control_route.webp'),
  location('assets/art/ui/control_location.webp'),
  party('assets/art/ui/control_party.webp'),
  medal('assets/art/ui/run_best.webp'),
  home('assets/art/ui/run_home.webp'),
  replay('assets/art/ui/run_replay.webp'),
  share('assets/art/ui/run_share.webp'),
  back,
  next,
  down,
  chevron,
  upChevron,
  downChevron,
  check,
  close,
  more,
  play('assets/art/ui/control_play.webp'),
  stop('assets/art/ui/control_stop.webp'),
  undo('assets/art/ui/control_undo.webp'),
  selected,
  unselected,
  external,
  copy,
  blocked,
  info('assets/art/ui/control_info.webp'),
  error,
  star,
  tag('assets/art/ui/control_tag.webp'),
  touch,
  history,
  sync('assets/art/ui/control_sync.webp'),
  update('assets/art/ui/control_update.webp'),
  cloudOff('assets/art/ui/control_cloud_off.webp'),
  download('assets/art/ui/control_download.webp'),
  filtered;

  const PathGlyph([this.asset]);
  final String? asset;
}

class PathIcon extends StatelessWidget {
  const PathIcon(
    this.glyph, {
    this.size,
    this.color,
    this.semanticLabel,
    this.enabled = true,
    super.key,
  });
  final PathGlyph? glyph;
  final double? size;
  final Color? color;
  final String? semanticLabel;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    final extent = size ?? theme.size ?? 24;
    final symbol = glyph;
    if (symbol == null) return SizedBox.square(dimension: extent);
    final ink = color ?? theme.color ?? Theme.of(context).colorScheme.onSurface;
    final path = symbol.asset;
    Widget face;
    if (path != null) {
      // A keyline in the control's foreground keeps gold edges legible on
      // parchment and outlines darker details on night themes.
      face = Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            path,
            color: ink,
            colorBlendMode: BlendMode.srcIn,
            excludeFromSemantics: true,
          ),
          if (enabled)
            Padding(
              padding: EdgeInsets.all(extent * .075),
              child: Image.asset(path, excludeFromSemantics: true),
            ),
        ],
      );
    } else {
      face = CustomPaint(painter: _InkGlyph(symbol, ink));
    }
    if ((symbol == PathGlyph.back ||
            symbol == PathGlyph.next ||
            symbol == PathGlyph.chevron ||
            symbol == PathGlyph.undo) &&
        Directionality.of(context) == TextDirection.rtl) {
      face = Transform.flip(flipX: true, child: face);
    }
    return Semantics(
      label: semanticLabel,
      excludeSemantics: true,
      child: SizedBox.square(dimension: extent, child: face),
    );
  }
}

class _InkGlyph extends CustomPainter {
  const _InkGlyph(this.symbol, this.ink);
  final PathGlyph symbol;
  final Color ink;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    final pen = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()..color = ink;
    void line(List<double> points, {bool solid = false}) {
      final p = Path()..moveTo(points[0], points[1]);
      for (int i = 2; i < points.length; i += 2) {
        p.lineTo(points[i], points[i + 1]);
      }
      if (solid) p.close();
      canvas.drawPath(p, solid ? fill : pen);
    }

    void ring() => canvas.drawCircle(const Offset(12, 12), 9, pen);
    void jewel(double x, double y, double r) =>
        line([x, y - r, x + r, y, x, y + r, x - r, y], solid: true);
    switch (symbol) {
      case PathGlyph.back:
      case PathGlyph.next:
      case PathGlyph.down:
        if (symbol == PathGlyph.back) {
          canvas.translate(24, 0);
          canvas.scale(-1, 1);
        }
        if (symbol == PathGlyph.down) {
          canvas.translate(24, 0);
          canvas.rotate(1.57079632679);
        }
        line([
          2,
          12,
          5,
          10.4,
          13,
          10.4,
          11,
          4,
          22,
          12,
          11,
          20,
          13,
          13.6,
          5,
          13.6,
        ], solid: true);
      case PathGlyph.chevron:
      case PathGlyph.upChevron:
      case PathGlyph.downChevron:
        if (symbol != PathGlyph.chevron) {
          canvas.translate(12, 12);
          canvas.rotate(
            symbol == PathGlyph.upChevron ? -1.57079632679 : 1.57079632679,
          );
          canvas.translate(-12, -12);
        }
        line([8, 4, 17, 12, 8, 20, 7, 17, 12, 12, 7, 7], solid: true);
      case PathGlyph.check:
        line([2, 12, 5, 10, 10, 14, 20, 4, 22, 6, 10, 20], solid: true);
      case PathGlyph.close:
        line([5, 5, 19, 19]);
        line([5, 19, 19, 5]);
        jewel(12, 12, 4);
      case PathGlyph.more:
        for (final y in [5.0, 12.0, 19.0]) {
          jewel(12, y, 2.7);
        }
      case PathGlyph.selected:
      case PathGlyph.unselected:
        ring();
        if (symbol == PathGlyph.selected) jewel(12, 12, 6);
      case PathGlyph.external:
        line([10, 5, 4, 5, 4, 20, 19, 20, 19, 14]);
        line([13, 3, 21, 3, 21, 11]);
        line([10, 14, 20, 4]);
      case PathGlyph.copy:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(8, 7, 12, 14),
            const Radius.circular(2),
          ),
          pen,
        );
        line([4, 16, 4, 3, 15, 3]);
      case PathGlyph.blocked:
        ring();
        line([6, 6, 18, 18]);
      case PathGlyph.error:
        ring();
        jewel(12, 16, 1.8);
        line([12, 7, 12, 12]);
      case PathGlyph.star:
        line([
          12,
          1,
          15,
          8,
          23,
          9,
          17,
          15,
          19,
          22,
          12,
          18,
          5,
          22,
          7,
          15,
          1,
          9,
          9,
          8,
        ], solid: true);
      case PathGlyph.touch:
        canvas.drawCircle(const Offset(10, 7), 4.7, pen..strokeWidth = 1.6);
        line([
          8,
          14,
          8,
          7,
          10,
          5,
          12,
          7,
          12,
          11,
          20,
          13,
          18,
          22,
          9,
          22,
          3,
          15,
          5,
          13,
        ], solid: true);
      case PathGlyph.history:
        canvas.drawArc(
          const Rect.fromLTWH(4, 4, 16, 16),
          3.55,
          5.28,
          false,
          pen,
        );
        line([2, 4, 2, 11, 9, 11], solid: true);
        line([12, 8, 12, 13, 15, 15]);
      case PathGlyph.filtered:
        line([3, 5, 21, 5, 14, 13, 14, 19, 10, 21, 10, 13], solid: true);
      default:
        assert(symbol.asset != null);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_InkGlyph oldDelegate) =>
      oldDelegate.ink != ink || oldDelegate.symbol != symbol;
}
