part of 'campaign_journey_view.dart';

JourneyTrail _templateForChapter(int chapter) => journeyLayout(chapter).trail;

// Keep controls and spline on one reachable trail while terrain fills
// the full display. Beyond a tablet width scenery expands on either side.
double _trailCenter(double x, double width) =>
    width / 2 + (x - .5) * math.min(width, 760.0);

/// Deterministic, terrain-driven isometric route geometry. Every chapter starts
/// and ends at x = 0.50 so adjacent chapters connect without seams.
double _routeX(int globalSlot) {
  const length = chapterSize + 2;
  final local = globalSlot % length;
  for (final span in _crossingSpans(
    _templateForChapter(globalSlot ~/ length),
  )) {
    if (local == span.startSlot || local == span.endSlot) {
      final start = globalSlot - local + span.startSlot;
      final a = _bendX(start), b = _bendX(start + 1);
      return (a + b) * .5 +
          (local == span.startSlot ? -1 : 1) * (b - a).clamp(-.035, .035) * .5;
    }
  }
  return _bendX(globalSlot);
}

double _bendX(int globalSlot) {
  const slotsPerChapter = chapterSize + 2;
  final chapter = globalSlot ~/ slotsPerChapter;
  final slot = globalSlot % slotsPerChapter;
  if (slot == 0 || slot > chapterSize) return .50;

  final template = _templateForChapter(chapter);
  return switch (template) {
    JourneyTrail.shorelineCove => const <double>[
      .50,
      .38,
      .28,
      .26,
      .34,
      .46,
      .58,
      .68,
      .72,
      .64,
      .52,
      .50,
      .50,
      .38,
      .28,
      .26,
      .34,
      .48,
      .62,
      .72,
      .70,
      .58,
      .46,
      .38,
      .44,
      .50,
    ][slot],
    JourneyTrail.forestClearing => const <double>[
      .50,
      .60,
      .70,
      .72,
      .62,
      .50,
      .38,
      .28,
      .26,
      .36,
      .48,
      .50,
      .50,
      .62,
      .72,
      .70,
      .58,
      .44,
      .32,
      .26,
      .32,
      .44,
      .56,
      .64,
      .58,
      .50,
    ][slot],
    JourneyTrail.steppedRidge => const <double>[
      .50,
      .36,
      .24,
      .24,
      .24,
      .38,
      .52,
      .66,
      .76,
      .76,
      .76,
      .62,
      .48,
      .34,
      .24,
      .24,
      .36,
      .50,
      .64,
      .76,
      .76,
      .64,
      .50,
      .38,
      .44,
      .50,
    ][slot],
    JourneyTrail.canyonPass => const <double>[
      .50,
      .64,
      .74,
      .74,
      .60,
      .44,
      .28,
      .26,
      .26,
      .40,
      .54,
      .68,
      .74,
      .64,
      .50,
      .34,
      .26,
      .26,
      .38,
      .52,
      .66,
      .72,
      .62,
      .52,
      .50,
      .50,
    ][slot],
    JourneyTrail.glacialBridge => const <double>[
      .50,
      .50,
      .38,
      .28,
      .28,
      .40,
      .50,
      .50,
      .62,
      .72,
      .72,
      .60,
      .50,
      .50,
      .38,
      .28,
      .28,
      .40,
      .50,
      .62,
      .72,
      .72,
      .60,
      .50,
      .50,
      .50,
    ][slot],
    JourneyTrail.ruinTerrace => const <double>[
      .50,
      .34,
      .26,
      .36,
      .50,
      .64,
      .74,
      .64,
      .50,
      .36,
      .26,
      .34,
      .48,
      .62,
      .74,
      .66,
      .52,
      .38,
      .26,
      .34,
      .48,
      .60,
      .68,
      .58,
      .50,
      .50,
    ][slot],
    JourneyTrail.lowFord => const <double>[
      .50,
      .40,
      .34,
      .37,
      .48,
      .61,
      .68,
      .68,
      .60,
      .47,
      .36,
      .30,
      .29,
      .35,
      .45,
      .57,
      .66,
      .71,
      .70,
      .62,
      .50,
      .39,
      .32,
      .33,
      .40,
      .50,
    ][slot],
    JourneyTrail.highTraverse => const <double>[
      .50,
      .60,
      .65,
      .61,
      .51,
      .40,
      .31,
      .29,
      .35,
      .48,
      .59,
      .68,
      .69,
      .60,
      .47,
      .36,
      .32,
      .32,
      .42,
      .55,
      .65,
      .71,
      .68,
      .58,
      .48,
      .50,
    ][slot],
    JourneyTrail.twinFalls => const <double>[
      .50,
      .43,
      .37,
      .37,
      .46,
      .58,
      .69,
      .72,
      .64,
      .51,
      .40,
      .31,
      .28,
      .33,
      .44,
      .56,
      .65,
      .65,
      .56,
      .44,
      .34,
      .30,
      .35,
      .45,
      .54,
      .50,
    ][slot],
  };
}

typedef _CrossingSpan = ({int startSlot, int endSlot, bool wood});

List<_CrossingSpan> _crossingSpans(JourneyTrail template) => switch (template) {
  JourneyTrail.shorelineCove => const [
    (startSlot: 11, endSlot: 12, wood: true),
  ],
  JourneyTrail.forestClearing => const [
    (startSlot: 11, endSlot: 12, wood: true),
  ],
  JourneyTrail.glacialBridge => const [
    (startSlot: 6, endSlot: 7, wood: false),
    (startSlot: 12, endSlot: 13, wood: false),
    (startSlot: 23, endSlot: 24, wood: false),
  ],
  JourneyTrail.canyonPass => const [(startSlot: 13, endSlot: 14, wood: false)],
  JourneyTrail.lowFord => const [(startSlot: 6, endSlot: 7, wood: true)],
  JourneyTrail.highTraverse => const [
    (startSlot: 16, endSlot: 17, wood: false),
  ],
  JourneyTrail.twinFalls => const [
    (startSlot: 2, endSlot: 3, wood: false),
    (startSlot: 16, endSlot: 17, wood: true),
  ],
  _ => const [],
};

class _JourneyWorldPainter extends CustomPainter {
  _JourneyWorldPainter({
    required this.cache,
    required this.pixelRatio,
    required this.scroll,

    required this.extent,
    required this.palette,
    required this.highContrast,
    required this.highestUnlocked,
  }) : super(repaint: Listenable.merge([scroll, GameAssetCache.instance]));

  final _WorldCache cache;
  final double pixelRatio;
  final ScrollController scroll;

  final double extent;
  final BoardPalette palette;
  final bool highContrast;
  final int highestUnlocked;

  static const int _slotsPerChapter = chapterSize + 2;
  static const int _rowsPerScene = _slotsPerChapter ~/ journeySceneCount;

  double _scrollOffset() => scroll.hasClients ? scroll.offset : 0.0;

  double _slotBottomY(int globalSlot, double viewportH, double offset) =>
      viewportH - (globalSlot * extent - offset);

  double _slotCenterY(int globalSlot, double viewportH, double offset) =>
      _slotBottomY(globalSlot, viewportH, offset) - extent * .5;

  ({Color ground, Color bank, Color water, Color waterLight, Color foam})
  _biomeColors(BiomeKind b) {
    final base = switch (b) {
      BiomeKind.ocean => (
        ground: const Color(0xff235166),
        bank: const Color(0xffc9b286),
        water: const Color(0xff165a75),
        waterLight: const Color(0xff2a8ea8),
        foam: const Color(0xffbcebf2),
      ),
      BiomeKind.forest => (
        ground: const Color(0xff345440),
        bank: const Color(0xff6b7c50),
        water: const Color(0xff1f5c6e),
        waterLight: const Color(0xff348294),
        foam: const Color(0xffbfe3e8),
      ),
      BiomeKind.winter => (
        ground: const Color(0xff527991),
        bank: const Color(0xff9bb8ca),
        water: const Color(0xff234c6b),
        waterLight: const Color(0xff3d789e),
        foam: const Color(0xffe1f3fc),
      ),
      BiomeKind.desert => (
        ground: const Color(0xff8c5538),
        bank: const Color(0xffbd8352),
        water: const Color(0xff266570),
        waterLight: const Color(0xff3c8c96),
        foam: const Color(0xffc7e8eb),
      ),
    };
    if (highContrast) {
      return (
        ground: palette.canvas,
        bank: palette.surface,
        water: palette.quiet,
        waterLight: palette.quiet,
        foam: palette.ink,
      );
    }
    final blend = palette.dark ? .26 : .14;
    return (
      ground: Color.lerp(base.ground, palette.canvas, blend)!,
      bank: Color.lerp(base.bank, palette.canvas, blend * .5)!,
      water: Color.lerp(base.water, palette.canvas, blend * .45)!,
      waterLight: Color.lerp(base.waterLight, palette.canvas, blend * .35)!,
      foam: base.foam,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final offset = _scrollOffset();
    final signature = (
      size,
      extent,
      palette,
      highContrast,
      highestUnlocked,
      pixelRatio,
    );
    if (cache.signature != signature) {
      cache.clear();
      cache.signature = signature;
    }
    // Anchor strips to the map rather than the viewport. Each strip is
    // rasterized once, including a margin for shadows across its edges.
    final stride = extent * _rowsPerScene;
    final first = (offset / stride).floor();
    final end = ((offset + size.height) / stride).ceil();
    const bleed = 24.0;
    final strip = Size(size.width, stride + 2 * bleed);
    final scale = math.min(
      pixelRatio,
      math.min(
        4096 / strip.longestSide,
        math.sqrt(
          (size.width > 550 ? 1600000 : 850000) / strip.width / strip.height,
        ),
      ),
    );
    final src = Rect.fromLTWH(
      0,
      bleed * scale,
      size.width * scale,
      stride * scale,
    );
    final paint = Paint()..filterQuality = FilterQuality.low;
    canvas.save();
    canvas.clipRect(Offset.zero & size, doAntiAlias: false);
    for (var index = first; index < end; index++) {
      final origin = index * stride;
      final image = cache.stripFor(index, () {
        final recorder = ui.PictureRecorder();
        final layer = Canvas(recorder)..scale(scale);
        _record(layer, strip, origin - bleed);
        final picture = recorder.endRecording();
        final result = picture.toImageSync(
          (strip.width * scale).ceil(),
          (strip.height * scale).ceil(),
        );
        picture.dispose();
        return result;
      });
      final bottom = size.height + offset - origin;
      canvas.drawImageRect(
        image,
        src,
        Rect.fromLTWH(0, bottom - stride, size.width, stride),
        paint,
      );
    }
    canvas.restore();
    cache.trim(first, end);
  }

  void _record(Canvas canvas, Size size, double offset) {
    final minSlot = math.max(0, (offset / extent).floor() - 3);
    final maxSlot = ((offset + size.height) / extent).ceil() + 3;

    canvas.save();
    canvas.clipRect(Offset.zero & size, doAntiAlias: false);

    _paintTerrain(canvas, size, offset, minSlot, maxSlot);
    _paintCrossings(canvas, size, offset, minSlot, maxSlot);
    _paintTrail(canvas, size, offset, minSlot, maxSlot);
    _paintBridges(canvas, size, offset, minSlot, maxSlot);
    _paintLandmarksAndProps(canvas, size, offset, minSlot, maxSlot);

    canvas.restore();
  }

  void _paintTerrain(
    Canvas canvas,
    Size size,
    double offset,
    int minSlot,
    int maxSlot,
  ) {
    final firstSceneIndex = minSlot ~/ _rowsPerScene;
    final lastSceneIndex = maxSlot ~/ _rowsPerScene;
    final overlap = extent * .65;

    // Draw from the bottom up. Only the feathered join needs a layer, and
    // its position is fixed in map coordinates even during a fast scroll.
    for (var index = firstSceneIndex; index <= lastSceneIndex; index++) {
      final bottom = _slotBottomY(index * _rowsPerScene, size.height, offset);
      final top = bottom - extent * _rowsPerScene;
      if (bottom + overlap < 0 || top - overlap > size.height) continue;
      final chapter = index ~/ journeySceneCount;
      final biome = biomeForChapter(chapter);
      final ground = _biomeColors(biome).ground;
      final frame = Rect.fromLTRB(
        0,
        top - overlap,
        size.width,
        bottom + overlap,
      );
      final image = highContrast
          ? null
          : cache.imageFor(journeyTerrainPath(biome));
      if (image == null) {
        canvas.drawRect(frame, Paint()..color = ground);
        continue;
      }

      // Keep both illustrated margins on tall phones. On wider layouts
      // crop vertically. Inset the source to exclude neighbouring panels.
      final panel = journeyPanel(chapter, index % journeySceneCount);
      final width = image.width / journeySceneCount;
      final bounds = Rect.fromLTWH(
        panel.column * width,
        0,
        width,
        image.height.toDouble(),
      ).deflate(4);
      final height = math.min(
        bounds.height,
        bounds.width * frame.height / frame.width,
      );
      final src = Alignment(
        0,
        panel.focusY,
      ).inscribe(Size(bounds.width / panel.zoom, height / panel.zoom), bounds);
      final texture = Paint()..filterQuality = FilterQuality.low;
      final tint = Paint()
        ..color = ground.withValues(alpha: palette.dark ? .25 : .055);

      void drawPart(Rect clip) {
        canvas.save();
        canvas.clipRect(clip, doAntiAlias: false);
        if (panel.mirrored) {
          canvas.translate(size.width, 0);
          canvas.scale(-1, 1);
        }
        canvas.drawImageRect(image, src, frame, texture);
        canvas.drawRect(clip, tint);
        canvas.restore();
      }

      if (index == 0 || bottom - overlap >= size.height) {
        drawPart(frame);
        continue;
      }
      final join = Rect.fromLTRB(0, bottom - overlap, size.width, frame.bottom);
      drawPart(Rect.fromLTRB(0, frame.top, size.width, join.top));
      canvas.saveLayer(join, Paint());
      drawPart(join);
      // Extend the mask past fractional edge pixels so no strip of the
      // unmasked upper panel survives at the bottom of the blend.
      canvas.drawRect(
        join.inflate(1),
        Paint()
          ..blendMode = BlendMode.dstIn
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.white, Colors.transparent],
          ).createShader(join),
      );
      canvas.restore();
    }
  }

  void _paintCrossings(
    Canvas canvas,
    Size size,
    double offset,
    int minSlot,
    int maxSlot,
  ) {
    if (highContrast) return;
    final firstChapter = minSlot ~/ _slotsPerChapter;
    final lastChapter = maxSlot ~/ _slotsPerChapter;

    for (var ch = firstChapter; ch <= lastChapter; ch++) {
      final template = _templateForChapter(ch);
      final biome = biomeForChapter(ch);
      final colors = _biomeColors(biome);
      for (final span in _crossingSpans(template)) {
        final gStart = ch * _slotsPerChapter + span.startSlot;
        final gEnd = ch * _slotsPerChapter + span.endSlot;
        if (gEnd < minSlot - 1 || gStart > maxSlot + 1) continue;

        final topY = _slotCenterY(gEnd, size.height, offset) - extent * .42;
        final bottomY =
            _slotCenterY(gStart, size.height, offset) + extent * .42;
        final centerY = (topY + bottomY) * .5;
        final halfH = (bottomY - topY) * .5;
        final phase = (ch % journeyCycleChapters) * 1.7 + span.startSlot * .5;

        Path riverBand(double extraHalfH) {
          const steps = 24;
          final path = Path();
          for (var i = 0; i <= steps; i++) {
            final t = i / steps;
            final x = t * size.width;
            final wave = math.sin(t * math.pi * 2.2 + phase) * 11.0;
            final y =
                centerY -
                (halfH + extraHalfH) +
                wave +
                math.sin(t * 21 + phase) * 4;
            if (i == 0) {
              path.moveTo(x, y);
            } else {
              path.lineTo(x, y);
            }
          }
          for (var i = steps; i >= 0; i--) {
            final t = i / steps;
            final x = t * size.width;
            final wave = math.sin(t * math.pi * 2.2 + phase) * 11.0;
            final y =
                centerY +
                (halfH + extraHalfH) +
                wave +
                math.cos(t * 16 - phase) * 4;
            path.lineTo(x, y);
          }
          path.close();
          return path;
        }

        canvas.drawPath(
          riverBand(5),
          Paint()..color = colors.bank.withValues(alpha: .52),
        );
        final waterPath = riverBand(0);
        final water = cache.imageFor(journeyRiverPath);
        final band = Rect.fromLTRB(0, topY - 16, size.width, bottomY + 16);
        if (water == null) {
          canvas.drawPath(
            waterPath,
            Paint()
              ..shader = LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [colors.water, colors.waterLight, colors.water],
              ).createShader(band),
          );
        } else {
          final h = water.height / BiomeKind.values.length;
          final strip = Rect.fromLTWH(
            0,
            biome.index * h,
            water.width.toDouble(),
            h,
          ).deflate(6);
          // The three glacial bridges expose different parts of the ice shelf.
          final section = span.startSlot ~/ _rowsPerScene;
          final source = biome == BiomeKind.winter
              ? Alignment(
                  section - 1.0,
                  0,
                ).inscribe(Size(strip.width * .62, strip.height), strip)
              : strip;
          canvas.save();
          canvas.clipPath(waterPath);
          canvas.drawImageRect(
            water,
            source,
            band,
            Paint()..filterQuality = FilterQuality.low,
          );
          if (palette.dark)
            canvas.drawRect(
              band,
              Paint()..color = colors.water.withValues(alpha: .32),
            );
          canvas.restore();
        }
        canvas.drawPath(
          waterPath,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = colors.foam.withValues(alpha: .65),
        );
      }
    }
  }

  Offset _slotPoint(int slot, double width, double viewportH, double offset) =>
      Offset(
        _trailCenter(_routeX(slot), width),
        _slotCenterY(slot, viewportH, offset),
      );

  Path _buildSmoothSpline(
    int fromSlot,
    int toSlot,
    double width,
    double viewportH,
    double offset,
  ) {
    final path = Path();
    if (fromSlot >= toSlot) return path;
    final p0 = _slotPoint(fromSlot, width, viewportH, offset);
    path.moveTo(p0.dx, p0.dy);
    for (var s = fromSlot; s < toSlot; s++) {
      final a = _slotPoint(math.max(0, s - 1), width, viewportH, offset);
      final b = _slotPoint(s, width, viewportH, offset);
      final c = _slotPoint(s + 1, width, viewportH, offset);
      final d = _slotPoint(s + 2, width, viewportH, offset);
      // Catmull-Rom to cubic Bezier conversion for C1-continuous curves.
      final cp1 = Offset(
        b.dx + (c.dx - a.dx) / 6.0,
        b.dy + (c.dy - a.dy) / 6.0,
      );
      final cp2 = Offset(
        c.dx - (d.dx - b.dx) / 6.0,
        c.dy - (d.dy - b.dy) / 6.0,
      );
      path.cubicTo(cp1.dx, cp1.dy, cp2.dx, cp2.dy, c.dx, c.dy);
    }
    return path;
  }

  int _slotForLevel(int level) => level + chapterFor(level) * 2;

  void _paintTrail(
    Canvas canvas,
    Size size,
    double offset,
    int minSlot,
    int maxSlot,
  ) {
    final reachedSlot = _slotForLevel(highestUnlocked);
    if (highContrast) {
      final fullSpline = _buildSmoothSpline(
        minSlot,
        maxSlot,
        size.width,
        size.height,
        offset,
      );

      final strokePaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;

      canvas.drawPath(
        fullSpline,
        strokePaint
          ..strokeWidth = 18
          ..color = palette.canvas,
      );
      if (reachedSlot >= minSlot) {
        final reachedEnd = math.min(maxSlot, reachedSlot);
        final reachedPath = _buildSmoothSpline(
          minSlot,
          reachedEnd,
          size.width,
          size.height,
          offset,
        );
        canvas.drawPath(
          reachedPath,
          strokePaint
            ..strokeWidth = 13
            ..color = palette.route,
        );
      }
      if (reachedSlot < maxSlot) {
        final lockedStart = math.max(minSlot, reachedSlot);
        final lockedPath = _buildSmoothSpline(
          lockedStart,
          maxSlot,
          size.width,
          size.height,
          offset,
        );
        canvas.drawPath(
          lockedPath,
          strokePaint
            ..strokeWidth = 13
            ..color = palette.mutedInk,
        );
      }
      return;
    }

    // Sample in world space so the ruts and gravel stay fixed while scrolling.
    final paint = Paint();
    for (var slot = minSlot; slot < maxSlot; slot++) {
      final y = _slotCenterY(slot, size.height, offset);
      if (y < -30 || y - extent > size.height + 30) continue;
      final biome = biomeForChapter(slot ~/ _slotsPerChapter);
      final (earth, light) = switch (biome) {
        BiomeKind.ocean => (const Color(0xffad6129), const Color(0xffffedb7)),
        BiomeKind.forest => (const Color(0xff734227), const Color(0xffffd788)),
        BiomeKind.winter => (const Color(0xff577499), const Color(0xfff7ffff)),
        BiomeKind.desert => (const Color(0xffa04320), const Color(0xffffcf84)),
      };
      final curve = _buildSmoothSpline(
        slot,
        slot + 1,
        size.width,
        size.height,
        offset,
      );
      for (final metric in curve.computeMetrics()) {
        final left = <Offset>[], right = <Offset>[];
        const steps = 16;
        for (var i = 0; i <= steps; i++) {
          final u = slot + i / steps;
          final t = metric.getTangentForOffset(metric.length * i / steps)!;
          final normal = Offset(-t.vector.dy, t.vector.dx);
          final radius = 19 + 2 * math.sin(5 * u);
          left.add(t.position - normal * (radius + 1.5 * math.sin(24 * u)));
          right.add(t.position + normal * (radius + 1.8 * math.sin(18 * u)));
        }
        final track = Path()..addPolygon([...left, ...right.reversed], true);
        canvas.drawPath(
          track,
          paint
            ..style = PaintingStyle.stroke
            ..strokeWidth = 4
            ..color = earth.withValues(alpha: .23),
        );
        canvas.drawPath(
          track,
          paint
            ..style = PaintingStyle.fill
            ..color = light.withValues(alpha: .58),
        );
        canvas.drawPath(
          curve,
          paint
            ..style = PaintingStyle.stroke
            ..strokeWidth = 23
            ..color = light.withValues(alpha: .32),
        );
        paint.style = PaintingStyle.fill;
        for (var i = 2; i < steps - 2; i++) {
          final seed =
              (slot % (journeyCycleChapters * _slotsPerChapter)) * 17 + i;
          final edge = seed.isEven ? left[i] : right[i];
          final point = Offset.lerp(
            edge,
            seed.isEven ? right[i] : left[i],
            .08 + .19 * math.cos(seed * 2.4),
          )!;
          final pebble = Rect.fromCenter(
            center: point,
            width: 2.8 + 1.6 * math.sin(seed),
            height: 2,
          );
          canvas.drawOval(pebble, paint..color = earth.withValues(alpha: .54));
          canvas.drawOval(
            pebble.shift(const Offset(0, -1)),
            paint..color = light.withValues(alpha: .86),
          );
        }
      }
    }
  }

  void _paintBridges(
    Canvas canvas,
    Size size,
    double offset,
    int minSlot,
    int maxSlot,
  ) {
    final firstChapter = minSlot ~/ _slotsPerChapter;
    final lastChapter = maxSlot ~/ _slotsPerChapter;

    for (var ch = firstChapter; ch <= lastChapter; ch++) {
      final template = _templateForChapter(ch);
      for (final span in _crossingSpans(template)) {
        final gStart = ch * _slotsPerChapter + span.startSlot;
        final gEnd = ch * _slotsPerChapter + span.endSlot;
        if (gEnd < minSlot - 1 || gStart > maxSlot + 1) continue;

        final bridge = highContrast
            ? null
            : cache.imageFor(span.wood ? journeyTimberPath : journeyStonePath);
        if (bridge != null) {
          final lower = _slotPoint(gStart, size.width, size.height, offset);
          final upper = _slotPoint(gEnd, size.width, size.height, offset);
          final axis = lower - upper;
          final center = (upper + lower) * .5;
          final deck = Rect.fromCenter(
            center: Offset.zero,
            width: 104,
            height: axis.distance + extent * 1.36,
          );
          canvas.save();
          canvas.translate(center.dx, center.dy);
          canvas.rotate(math.atan2(-axis.dx, axis.dy));
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              deck.deflate(7).shift(const Offset(4, 9)),
              const Radius.circular(12),
            ),
            Paint()
              ..color = const Color(0x7628140e)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
          );
          canvas.drawImageRect(
            bridge,
            Rect.fromLTWH(
              0,
              0,
              bridge.width.toDouble(),
              bridge.height.toDouble(),
            ),
            deck,
            Paint()..filterQuality = FilterQuality.medium,
          );
          canvas.restore();
          continue;
        }
        final pStart = _slotPoint(gStart - 1, size.width, size.height, offset);
        final pEnd = _slotPoint(gEnd + 1, size.width, size.height, offset);
        final entry = Offset.lerp(
          pStart,
          _slotPoint(gStart, size.width, size.height, offset),
          .46,
        )!;
        final exit = Offset.lerp(
          _slotPoint(gEnd, size.width, size.height, offset),
          pEnd,
          .54,
        )!;

        // Build coherent bridge spine passing through entry -> span nodes -> exit.
        final points = <Offset>[
          entry,
          for (var s = gStart; s <= gEnd; s++)
            _slotPoint(s, size.width, size.height, offset),
          exit,
        ];
        final bridgePath = Path()..moveTo(points.first.dx, points.first.dy);
        for (var i = 1; i < points.length; i++) {
          final prev = points[i - 1];
          final curr = points[i];
          final mid = Offset(
            (prev.dx + curr.dx) * .5,
            (prev.dy + curr.dy) * .5,
          );
          bridgePath.quadraticBezierTo(prev.dx, prev.dy, mid.dx, mid.dy);
          if (i == points.length - 1) {
            bridgePath.lineTo(curr.dx, curr.dy);
          }
        }

        final deckColor = highContrast
            ? palette.card
            : (span.wood ? const Color(0xffc99052) : const Color(0xffb7b2a6));
        final railColor = highContrast
            ? palette.ink
            : (span.wood ? const Color(0xff784922) : const Color(0xff6b6963));
        final shadowColor = Colors.black.withValues(alpha: .28);

        // 1. Bridge shadow on river.
        canvas.save();
        canvas.translate(0, 8);
        canvas.drawPath(
          bridgePath,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 34
            ..strokeCap = StrokeCap.butt
            ..strokeJoin = StrokeJoin.round
            ..color = shadowColor,
        );
        canvas.restore();

        // 2. Side railings / parapets.
        canvas.drawPath(
          bridgePath,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 34
            ..strokeCap = StrokeCap.butt
            ..strokeJoin = StrokeJoin.round
            ..color = railColor,
        );

        // 3. Continuous bridge deck.
        canvas.drawPath(
          bridgePath,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 26
            ..strokeCap = StrokeCap.butt
            ..strokeJoin = StrokeJoin.round
            ..color = deckColor,
        );

        // 4. Plank / cobble joints and bank abutments along the bridge.
        final metrics = bridgePath.computeMetrics();
        final plankPaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = railColor.withValues(alpha: .42);
        final abutmentPaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 7.0
          ..strokeCap = StrokeCap.round
          ..color = railColor;
        final postPaint = Paint()..color = railColor;
        for (final metric in metrics) {
          final len = metric.length;
          for (final endOffset in [2.0, math.max(2.0, len - 2.0)]) {
            final tan = metric.getTangentForOffset(endOffset);
            if (tan == null) continue;
            final normal = Offset(-tan.vector.dy, tan.vector.dx);
            canvas.drawLine(
              tan.position + normal * 15.5,
              tan.position - normal * 15.5,
              abutmentPaint,
            );
          }
          for (var d = 10.0; d < len - 8.0; d += 12.0) {
            final tan = metric.getTangentForOffset(d);
            if (tan == null) continue;
            final normal = Offset(-tan.vector.dy, tan.vector.dx);
            final p1 = tan.position + normal * 13;
            final p2 = tan.position - normal * 13;
            canvas.drawLine(p1, p2, plankPaint);
            if ((d ~/ 12) % 2 == 0) {
              canvas.drawCircle(tan.position + normal * 15.5, 2.8, postPaint);
              canvas.drawCircle(tan.position - normal * 15.5, 2.8, postPaint);
            }
          }
        }
      }
    }
  }

  void _paintLandmarksAndProps(
    Canvas canvas,
    Size size,
    double offset,
    int minSlot,
    int maxSlot,
  ) {
    if (highContrast) return;

    void drawSprite(
      String path,
      Offset center,
      double maxDim, {
      bool shadow = true,
    }) {
      final img = cache.imageFor(path);
      if (img == null) return;
      final aspect = img.width / math.max(1, img.height);
      final w = aspect >= 1 ? maxDim : maxDim * aspect;
      final h = aspect >= 1 ? maxDim / aspect : maxDim;
      if (shadow) {
        canvas.drawOval(
          Rect.fromCenter(
            center: center.translate(0, h * .38),
            width: w * .72,
            height: h * .20,
          ),
          Paint()
            ..color = Colors.black.withValues(alpha: .20)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
        );
      }
      final src = Rect.fromLTWH(
        0,
        0,
        img.width.toDouble(),
        img.height.toDouble(),
      );
      final dst = Rect.fromCenter(center: center, width: w, height: h);
      canvas.drawImageRect(
        img,
        src,
        dst,
        Paint()..filterQuality = FilterQuality.medium,
      );
    }

    for (var globalSlot = minSlot; globalSlot <= maxSlot; globalSlot++) {
      final chapter = globalSlot ~/ _slotsPerChapter;
      final position = globalSlot % _slotsPerChapter;
      if (position == 0 || position > chapterSize) continue;

      final template = _templateForChapter(chapter);
      final biome = biomeForChapter(chapter);
      final spans = _crossingSpans(template);
      final nearCrossing = spans.any(
        (span) =>
            position >= span.startSlot - 1 && position <= span.endSlot + 1,
      );
      if (nearCrossing) continue;

      final stopX = _routeX(globalSlot);
      final onRight = stopX <= .52;
      final sideX = onRight ? size.width * .80 : size.width * .20;
      final centerY = _slotCenterY(globalSlot, size.height, offset);
      final section = position ~/ _rowsPerScene;
      final view = journeyPanel(chapter, section);
      final panel = view.column;
      final scenes = journeyScenes(biome);
      final scene = scenes[panel];

      // Move landmarks away from bridges and keep adjacent sections apart.
      final landmarkSlot = switch (template) {
        JourneyTrail.glacialBridge => const [4, 16, 20],
        JourneyTrail.canyonPass => const [5, 16, 22],
        JourneyTrail.ruinTerrace => const [5, 14, 23],
        JourneyTrail.lowFord => const [3, 12, 21],
        // The reflected mill stream is on the right at the upper bend.
        JourneyTrail.highTraverse => const [6, 14, 21],
        JourneyTrail.twinFalls => const [7, 12, 21],
        _ => const [5, 15, 22],
      }[section];
      // The coastal illustrations include their own waterline. Keep them
      // on results, and let the painted beach supply the surf and tide pools.
      if (biome == BiomeKind.ocean) {
        if (position != landmarkSlot) continue;
        // Panel 0 has surf on the left, panel 2 on the right. Panel 1
        // has dry sand on both sides through the middle of the scene.
        final inlandRight = switch (panel) {
          0 => !view.mirrored,
          2 => view.mirrored,
          _ => onRight,
        };
        if (inlandRight != onRight) continue;
        final x = size.width * (onRight ? .76 : .24);
        final palm = panel != 1;
        final diameter = math.min(palm ? 84.0 : 52.0, size.width * .21);
        if ((stopX * size.width - x).abs() < diameter / 2 + 44) continue;
        drawSprite(
          palm ? journeyPalmPath : journeyShellsPath,
          Offset(x, centerY),
          diameter,
        );
        continue;
      }
      if (position == landmarkSlot) {
        final diameter = math.min(126.0, size.width * .34);
        drawSprite(scene.landmark, Offset(sideX, centerY), diameter);
        continue;
      }
      if (biome != BiomeKind.winter &&
          template == JourneyTrail.ruinTerrace &&
          position == 10) {
        drawSprite(
          'assets/art/journey/iso_ruin_terrace.png',
          Offset(sideX, centerY),
          90,
        );
        continue;
      }

      // Small clusters flank the route. Keep them out of the transition
      // strips and never repeat the same prop above and below a landmark.
      final distance = position - landmarkSlot;
      if (distance.abs() != 3 || position % _rowsPerScene == 0) continue;
      final companion = scenes[(panel + 1) % journeySceneCount].prop;
      final alternate = companion == scene.prop
          ? scenes[(panel + 2) % journeySceneCount].prop
          : companion;
      final prop = distance < 0 ? scene.prop : alternate;
      final inset = distance < 0 ? .22 : .17;
      drawSprite(
        prop,
        Offset(size.width * (onRight ? 1 - inset : inset), centerY),
        distance < 0 ? 48 : 58,
      );
    }
  }

  @override
  bool shouldRepaint(_JourneyWorldPainter oldDelegate) =>
      pixelRatio != oldDelegate.pixelRatio ||
      scroll != oldDelegate.scroll ||
      extent != oldDelegate.extent ||
      palette != oldDelegate.palette ||
      highContrast != oldDelegate.highContrast ||
      highestUnlocked != oldDelegate.highestUnlocked;
}

/// Retain the visible strips and nearby returns, capped at five on phones.
class _WorldCache {
  final strips = <int, ui.Image>{};
  final _pending = <int, Set<String>>{};
  final _missing = <String>{};

  ui.Image? imageFor(String path) {
    final image = GameAssetCache.instance.imageFor(path);
    if (image == null) _missing.add(path);
    return image;
  }

  // A neighboring chapter finishing its preload must not invalidate
  // already complete terrain. Only redraw strips waiting for that art.
  ui.Image stripFor(int index, ui.Image Function() render) {
    final cached = strips[index];
    final pending = _pending[index];
    if (cached != null &&
        (pending == null || !pending.any(GameAssetCache.instance.isLoaded)))
      return cached;
    _missing.clear();
    final image = render();
    cached?.dispose();
    if (_missing.isEmpty) {
      _pending.remove(index);
    } else {
      _pending[index] = Set.of(_missing);
    }
    return strips[index] = image;
  }

  Object? signature;

  void trim(int first, int end) {
    while (strips.length > math.max(5, end - first)) {
      final center = first + end - 1;
      final farthest = strips.keys.reduce(
        (a, b) => (2 * a - center).abs() > (2 * b - center).abs() ? a : b,
      );
      _pending.remove(farthest);
      strips.remove(farthest)?.dispose();
    }
  }

  void clear() {
    for (final image in strips.values) {
      image.dispose();
    }
    strips.clear();
    _pending.clear();
  }
}

class _CloudGate extends StatelessWidget {
  const _CloudGate({
    required this.chapter,
    required this.inset,
    required this.animation,
    required this.palette,
  });
  final int chapter;
  final double inset;
  final Animation<double> animation;
  final BoardPalette palette;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: animation,
    child: Image.asset(
      'assets/art/biomes/chapter_clouds.webp',
      fit: BoxFit.fill,
      excludeFromSemantics: true,
      color: palette.dark ? const Color(0xff8896bd) : null,
      colorBlendMode: BlendMode.modulate,
    ),
    builder: (context, child) {
      final t = animation.value;
      final split = const Interval(
        .24,
        1,
        curve: Curves.easeInOutCubic,
      ).transform(t);
      return Stack(
        fit: StackFit.expand,
        children: [
          Opacity(
            opacity: 1 - split,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: palette.dark
                      ? const [
                          Color(0xff172941),
                          Color(0xff495775),
                          Color(0xff495775),
                          Color(0x00495775),
                        ]
                      : const [
                          Color(0xff589bc3),
                          Color(0xffbde5ef),
                          Color(0xffffeed5),
                          Color(0x00ffeed5),
                        ],
                  stops: const [0, .4, .65, .83],
                ),
              ),
            ),
          ),
          if (split == 0)
            child!
          else if (split < 1)
            for (final side in [-1.0, 1.0])
              FractionalTranslation(
                translation: Offset(side * split * .7, -split * .24),
                child: ShaderMask(
                  blendMode: BlendMode.dstIn,
                  shaderCallback: (bounds) => LinearGradient(
                    begin: Alignment(side, 0),
                    end: Alignment(-side, 0),
                    colors: const [Colors.white, Colors.transparent],
                    stops: const [.43, .61],
                  ).createShader(bounds),
                  child: child!,
                ),
              ),
          Padding(
            padding: EdgeInsets.only(top: inset),
            child: Center(
              child: Opacity(
                opacity: 1 - split,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: palette.surface,
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(
                      color: const Color(0xffc79546),
                      width: 2,
                    ),
                    boxShadow: const [
                      BoxShadow(color: Color(0xff946635), offset: Offset(0, 2)),
                      BoxShadow(
                        color: Color(0x44354d68),
                        blurRadius: 12,
                        offset: Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(7, 6, 18, 6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        DecoratedBox(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: palette.route,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(8),
                            child: PathIcon(
                              t < .16 ? PathGlyph.lock : PathGlyph.unlock,
                              size: 18,
                              color: palette.onRoute,
                              semanticLabel: t < .16 ? 'Locked' : 'Unlocked',
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            'Chapter ${chapter + 1}',
                            style: GameText.heading(palette),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}
