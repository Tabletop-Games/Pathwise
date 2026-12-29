part of 'puzzle_board.dart';

enum _CueKind { edge, rewind, slide, portal, unlock, pass, finish }

/// A single light response, in board units. The route remains authoritative.
class _BoardCue {
  const _BoardCue(this.kind, this.cell, this.other, this.outward);
  final _CueKind kind;
  final int cell;
  final int? other;
  final Offset? outward;

  void paint(_BoardEffects fx, double t) {
    final a = fx.center(cell);
    final u = Curves.easeOut.transform(t);
    final wave = math.sin(t * math.pi);
    final c = fx.canvas;
    c.save();
    c.scale(fx.side);
    switch (kind) {
      case _CueKind.edge:
        final n = outward!;
        c.translate(a.dx, a.dy);
        c.rotate(n.direction);
        c.clipRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTRB(-.47, -.47, .47, .47),
            const Radius.circular(tileCorner),
          ),
        );
        c.scale(1, 1 + u);
        fx.light(
          Offset(.5 - .04 * wave, 0),
          .27,
          fx.palette.accent,
          .85 * wave,
        );
      case _CueKind.rewind:
        final b = fx.center(other!);
        if (fx.puzzle.isPortalJump(cell, other!)) {
          fx.transfer(a, b, u);
        } else {
          // A tapered afterimage folds into the moving tip.
          final d = b - a;
          c.translate(a.dx, a.dy);
          c.rotate(d.direction);
          final x = .08 + .67 * u;
          c.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTRB(x, -.105 * (1 - u), .86, .105 * (1 - u)),
              const Radius.circular(.11),
            ),
            Paint()
              ..shader = LinearGradient(
                colors: [
                  fx.palette.route.withValues(alpha: .03),
                  fx.palette.route.withValues(alpha: .46 * (1 - u)),
                ],
              ).createShader(Rect.fromLTRB(x, -.1, .86, .1)),
          );
        }
      case _CueKind.slide:
        final b = fx.center(other!);
        final p = Offset.lerp(a, b, u)!;
        c.translate(p.dx, p.dy);
        c.rotate((b - a).direction);
        c.scale(2.5, 1);
        fx.light(Offset.zero, .21, const Color(0xff94edff), wave);
        fx.light(Offset.zero, .105, Colors.white, wave);
      case _CueKind.portal:
        fx.transfer(a, fx.center(other!), t);
      case _CueKind.unlock:
        fx.light(a, .43, fx.palette.accent, .42 * wave);
        fx.sweep(fx.center(other!), u, .37);
      case _CueKind.pass:
        fx.light(a, .4, fx.palette.accent, .54 * wave);
      case _CueKind.finish:
        fx.rim(a, .30 + .14 * u, fx.palette.accent, wave);
        fx.sweep(a, u, .275);
    }
    c.restore();
  }
}

class _BoardEffects {
  const _BoardEffects(this.canvas, this.puzzle, this.palette, this.side);
  final Canvas canvas;
  final Puzzle puzzle;
  final BoardPalette palette;
  final double side;
  Offset center(int cell) => TipTracker.centerOf(puzzle, cell);

  void light(Offset p, double radius, Color hue, double strength) {
    final bounds = Rect.fromCircle(center: p, radius: radius);
    canvas.drawOval(
      bounds,
      Paint()
        ..shader = RadialGradient(
          colors: [
            hue.withValues(alpha: strength),
            hue.withValues(alpha: 0),
          ],
        ).createShader(bounds),
    );
  }

  void rim(Offset p, double radius, Color hue, double strength) {
    final bounds = Rect.fromCircle(center: p, radius: radius);
    canvas.drawOval(
      bounds,
      Paint()
        ..shader = RadialGradient(
          stops: const [0, .68, .93, 1],
          colors: [
            hue.withValues(alpha: 0),
            hue.withValues(alpha: 0),
            hue.withValues(alpha: .64 * strength),
            hue.withValues(alpha: 0),
          ],
        ).createShader(bounds),
    );
  }

  void sweep(Offset p, double t, double radius) {
    canvas.save();
    canvas.clipPath(
      Path()..addOval(Rect.fromCircle(center: p, radius: radius)),
    );
    canvas.translate(p.dx, p.dy);
    canvas.rotate(.38);
    canvas.scale(1, 3);
    light(
      Offset((t - .5) * radius * 2.8, 0),
      radius * .52,
      Colors.white,
      .46 * math.sin(math.pi * t),
    );
    canvas.restore();
  }

  void transfer(Offset a, Offset b, double t) {
    // The two vortices exchange light locally. No line crosses unused tiles.
    for (final entering in [true, false]) {
      final p = entering ? a : b;
      final phase = entering
          ? (t / .56).clamp(0.0, 1.0)
          : ((t - .19) / .81).clamp(0.0, 1.0);
      if (phase == 0 || phase == 1) continue;
      final wave = math.sin(phase * math.pi);
      final u = entering ? 1 - phase : phase;
      final hue = entering ? const Color(0xffcb83ff) : const Color(0xff64fcff);
      rim(p, .18 + .31 * u, hue, wave);
      light(p, .35, hue, .7 * wave);
      light(p, .18, Colors.white, wave * (1 - u));
      canvas.save();
      canvas.translate(p.dx, p.dy);
      canvas.rotate((entering ? 1 : -1) * phase * 4);
      final range = .09 + .33 * u;
      for (var i = 0; i < 3; i++) {
        canvas.rotate(math.pi * 2 / 3);
        final arc = Rect.fromCircle(center: Offset.zero, radius: range);
        canvas.drawArc(
          arc,
          0,
          1.42,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = .035 * wave
            ..shader = SweepGradient(
              startAngle: 0,
              endAngle: 1.42,
              colors: [
                hue.withValues(alpha: 0),
                Colors.white.withValues(alpha: wave),
              ],
            ).createShader(arc),
        );
        final spark = Offset.fromDirection(1.42, range);
        canvas.drawCircle(
          spark,
          .033 * wave,
          Paint()..color = Colors.white.withValues(alpha: wave),
        );
      }
      canvas.restore();
    }
  }

  void blocked(RejectedMove move, int next, double t) {
    final a = center(move.from), b = center(move.target);
    final u = Curves.easeOut.transform(t);
    final wave = math.sin(t * math.pi);
    canvas.save();
    canvas.scale(side);
    switch (move.reason) {
      case MoveRejection.checkpoint:
      case MoveRejection.finish:
        if (next > 0 && next <= puzzle.checkpoints.length) {
          rim(
            center(puzzle.checkpoints[next - 1]),
            .44 - .13 * u,
            palette.route,
            wave,
          );
        }
      case MoveRejection.gate:
        if (puzzle.gate case (final key, _)) sweep(center(key), u, .36);
      case MoveRejection.revisit:
        final p = Offset.lerp(a, b, .52 + .25 * u)!;
        light(p, .28, palette.rejection, .85 * wave);
      case MoveRejection.ice:
        sweep(a, 1 - u, .32);
      case MoveRejection.portal:
        transfer(a, b, u);
      default:
        break;
    }
    canvas.restore();
  }
}
