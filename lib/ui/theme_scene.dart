import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../model/app_themes.dart';
import '../model/theme_mastery.dart';
import '../model/user_preferences.dart';
import 'art/game_assets.dart';

class _Inlay extends InheritedWidget {
  const _Inlay(this.color, {required super.child});
  final Color? color;
  @override
  bool updateShouldNotify(_Inlay old) => old.color != color;
}

enum _Weather { snow, petals, embers, rain, stars }

class ThemeScene extends StatefulWidget {
  const ThemeScene({
    required this.theme,
    required this.stage,
    required this.child,
    this.scenic = true,
    this.preview = false,
    this.thumbnail = false,
    this.night,
    super.key,
  });
  final PathwiseTheme theme;
  final ThemeStage stage;
  final Widget child;
  final bool scenic, preview, thumbnail;
  final bool? night;
  static Widget withoutInlay(Widget child) => _Inlay(null, child: child);
  static Color? inlayOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_Inlay>()?.color;
  @override
  State<ThemeScene> createState() => _SceneState();
}

class _SceneState extends State<ThemeScene>
    with SingleTickerProviderStateMixin {
  late final clock = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 24),
  );
  Timer? timer;
  bool get cycle => widget.stage.index >= ThemeStage.dusk.index;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    sync();
  }

  @override
  void didUpdateWidget(ThemeScene old) {
    super.didUpdateWidget(old);
    sync();
  }

  void sync() {
    final moving =
        !widget.thumbnail &&
        widget.stage != ThemeStage.original &&
        !MediaQuery.disableAnimationsOf(context) &&
        !MediaQuery.highContrastOf(context) &&
        (widget.scenic || widget.preview);
    if (moving && !clock.isAnimating) clock.repeat();
    if (!moving) clock.stop();
    timer?.cancel();
    if (!widget.thumbnail && cycle && widget.night == null)
      timer = Timer.periodic(
        const Duration(minutes: 5),
        (_) => setState(() {}),
      );
  }

  @override
  void dispose() {
    timer?.cancel();
    clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.theme, p = BoardPalette.palettes[t]!;
    final stage = widget.stage;

    final hour = DateTime.now().hour;
    final night = cycle && (widget.night ?? (hour >= 18 || hour < 6));
    final weather = switch (t) {
      PathwiseTheme.glacier ||
      PathwiseTheme.chalk ||
      PathwiseTheme.highPass ||
      PathwiseTheme.midnightSlate => _Weather.snow,
      PathwiseTheme.sakura ||
      PathwiseTheme.koi ||
      PathwiseTheme.violet ||
      PathwiseTheme.orchidNight ||
      PathwiseTheme.citrusGrove => _Weather.petals,
      PathwiseTheme.emberGlow ||
      PathwiseTheme.canyon ||
      PathwiseTheme.gilded ||
      PathwiseTheme.copperSky ||
      PathwiseTheme.warmWalnut ||
      PathwiseTheme.terracotta => _Weather.embers,
      PathwiseTheme.blackwater ||
      PathwiseTheme.oceanicBreeze ||
      PathwiseTheme.tidal ||
      PathwiseTheme.forestMint ||
      PathwiseTheme.crt => _Weather.rain,
      _ => _Weather.stars,
    };
    final metal = switch (weather) {
      _Weather.snow => const Color(0xff91c7eb),
      _Weather.rain => const Color(0xff5ad3bc),
      _Weather.petals => const Color(0xffe99997),
      _Weather.embers => const Color(0xffed9756),
      _ => const Color(0xffe1b14c),
    };
    final strength = widget.preview
        ? 1.0
        : widget.scenic
        ? (p.dark ? .55 : .82)
        : .23;
    return _Inlay(
      stage.index >= 2 ? metal : null,
      child: ColoredBox(
        color: p.canvas,
        child: Stack(
          fit: StackFit.passthrough,
          children: [
            Positioned.fill(
              child: ClipRect(
                child: AnimatedBuilder(
                  animation: clock,
                  child: Image.asset(
                    themeBackground(t),
                    cacheWidth: widget.thumbnail ? 384 : null,
                    fit: BoxFit.cover,
                    alignment: Alignment.bottomCenter,
                    opacity: AlwaysStoppedAnimation(strength),
                    excludeFromSemantics: true,
                  ),
                  builder: (_, image) => Transform.scale(
                    scale: 1.035 + .035 * math.sin(clock.value * 2 * math.pi),
                    alignment: Alignment.bottomCenter,
                    child: image,
                  ),
                ),
              ),
            ),
            if (cycle)
              Positioned.fill(
                child: ColoredBox(
                  color: night
                      ? const Color(0x74392273)
                      : const Color(0x26ffbe52),
                ),
              ),
            if (stage != ThemeStage.original)
              Positioned.fill(
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _Air(
                      clock,
                      stage.index >= 3 ? weather : null,
                      metal,
                      night,
                    ),
                  ),
                ),
              ),
            if (!widget.preview)
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        p.canvas,
                        p.canvas,
                        p.canvas.withValues(alpha: widget.scenic ? .12 : .65),
                        p.canvas.withValues(alpha: .42),
                      ],
                      stops: const [0, .36, .8, 1],
                    ),
                  ),
                ),
              ),
            widget.child,
          ],
        ),
      ),
    );
  }
}

class _Air extends CustomPainter {
  _Air(this.clock, this.weather, this.metal, this.night)
    : super(repaint: clock);
  final Animation<double> clock;
  final _Weather? weather;
  final Color metal;
  final bool night;
  @override
  void paint(Canvas canvas, Size size) {
    final t = clock.value, w = size.width, h = size.height;
    final light = Offset(w * (.35 + .18 * math.sin(2 * math.pi * t)), h * .36);
    canvas.drawCircle(
      light,
      w * .8,
      Paint()
        ..shader = RadialGradient(
          colors: [
            (night ? Colors.white : metal).withValues(alpha: .28),
            Colors.transparent,
          ],
        ).createShader(Rect.fromCircle(center: light, radius: w * .8)),
    );
    final paint = Paint()..strokeCap = StrokeCap.round;
    for (var i = 0; i < (weather == null ? 9 : 40); i++) {
      final f = (i * .618 + t * (weather == _Weather.rain ? 8 : 1 + i % 3)) % 1;
      final y = weather == _Weather.embers ? 1 - f : f;
      final x = (i * .377 + .11 + .05 * math.sin(6.283 * t + i)) % 1;
      final c = Offset(w * x, h * y);
      final r = 1.3 + i % 4 * .65;
      paint.color = (switch (weather) {
        _Weather.petals => const Color(0xffffbdcf),
        _Weather.embers => const Color(0xffffb656),
        null => metal,
        _ => Colors.white,
      }).withValues(alpha: .76 * math.sin(math.pi * f));
      switch (weather) {
        case _Weather.rain:
          canvas.drawLine(c, c + Offset(-r, 4 * r), paint..strokeWidth = 1);
        case _Weather.petals:
          canvas.save();
          canvas.translate(c.dx, c.dy);
          canvas.rotate(i + 6.283 * t);
          canvas.drawOval(
            Rect.fromCenter(
              center: Offset.zero,
              width: r * 3,
              height: r * 1.55,
            ),
            paint,
          );
          canvas.restore();
        case _Weather.stars:
          canvas.drawLine(
            c - Offset(r, 0),
            c + Offset(r, 0),
            paint..strokeWidth = 1.4,
          );
          canvas.drawLine(
            c - Offset(0, r * 1.6),
            c + Offset(0, r * 1.6),
            paint,
          );
        default:
          canvas.drawCircle(c, r * .78, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_Air old) =>
      weather != old.weather || metal != old.metal || night != old.night;
}
