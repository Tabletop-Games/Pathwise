part of 'campaign_journey_view.dart';

enum _ChapterTemplate {
  shorelineCove,
  forestClearing,
  steppedRidge,
  canyonPass,
  glacialBridge,
  ruinTerrace,
}

_ChapterTemplate _templateForChapter(int chapter) {
  const templates = _ChapterTemplate.values;
  final raw = (chapter * 5 + (chapter ~/ 3)) % templates.length;
  if (chapter > 0) {
    final prev = ((chapter - 1) * 5 + ((chapter - 1) ~/ 3)) % templates.length;
    if (raw == prev) {
      return templates[(raw + 1) % templates.length];
    }
  }
  return templates[raw];
}

/// Deterministic, terrain-driven isometric route geometry. Every chapter starts
/// and ends at x = 0.50 so adjacent chapters connect without seams.
double _routeX(int globalSlot) {
  const slotsPerChapter = chapterSize + 2;
  final chapter = globalSlot ~/ slotsPerChapter;
  final slot = globalSlot % slotsPerChapter;
  if (slot == 0 || slot > chapterSize) return .50;

  final template = _templateForChapter(chapter);
  return switch (template) {
    _ChapterTemplate.shorelineCove => const <double>[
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
    _ChapterTemplate.forestClearing => const <double>[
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
    _ChapterTemplate.steppedRidge => const <double>[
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
    _ChapterTemplate.canyonPass => const <double>[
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
    _ChapterTemplate.glacialBridge => const <double>[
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
    _ChapterTemplate.ruinTerrace => const <double>[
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
  };
}

typedef _CrossingSpan = ({int startSlot, int endSlot, bool wood});

List<_CrossingSpan> _crossingSpans(_ChapterTemplate template) =>
    switch (template) {
      _ChapterTemplate.shorelineCove => const [
        (startSlot: 11, endSlot: 12, wood: true),
      ],
      _ChapterTemplate.forestClearing => const [
        (startSlot: 11, endSlot: 12, wood: true),
      ],
      _ChapterTemplate.glacialBridge => const [
        (startSlot: 6, endSlot: 7, wood: false),
        (startSlot: 12, endSlot: 13, wood: false),
        (startSlot: 23, endSlot: 24, wood: false),
      ],
      _ChapterTemplate.canyonPass => const [
        (startSlot: 13, endSlot: 14, wood: false),
      ],
      _ => const [],
    };

class _JourneyWorldPainter extends CustomPainter {
  _JourneyWorldPainter({
    required this.scroll,
    required this.extent,
    required this.palette,
    required this.highContrast,
    required this.highestUnlocked,
  }) : super(repaint: Listenable.merge([scroll, GameAssetCache.instance]));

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
          : GameAssetCache.instance.imageFor(journeyTerrainPath(biome));
      if (image == null) {
        canvas.drawRect(frame, Paint()..color = ground);
        continue;
      }

      // Keep both illustrated margins on tall phones. On wider layouts
      // crop vertically. Inset the source to exclude neighbouring panels.
      final panel = journeySceneIndex(chapter, index % journeySceneCount);
      final width = image.width / journeySceneCount;
      final bounds = Rect.fromLTWH(
        panel * width,
        0,
        width,
        image.height.toDouble(),
      ).deflate(4);
      final height = math.min(
        bounds.height,
        bounds.width * frame.height / frame.width,
      );
      final src = Alignment.center.inscribe(Size(bounds.width, height), bounds);
      final texture = Paint()..filterQuality = FilterQuality.low;
      final tint = Paint()
        ..color = ground.withValues(alpha: palette.dark ? .25 : .055);

      void drawPart(Rect clip) {
        canvas.save();
        canvas.clipRect(clip, doAntiAlias: false);
        if (biome == BiomeKind.ocean && panel == 1) {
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
      canvas.drawRect(
        join,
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
        final phase = (ch * 1.7 + span.startSlot * .5);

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
        final water = GameAssetCache.instance.imageFor(journeyRiverPath);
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
      Offset(_routeX(slot) * width, _slotCenterY(slot, viewportH, offset));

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

    final brush = Paint();
    for (var slot = maxSlot - 1; slot >= minSlot; slot--) {
      final y = _slotCenterY(slot, size.height, offset);
      if (y < -16 || y - extent > size.height + 16) continue;
      final chapter = slot ~/ _slotsPerChapter;
      final local = slot % _slotsPerChapter;
      final spans = _crossingSpans(_templateForChapter(chapter));
      final reached = slot < reachedSlot;
      final stone = !reached
          ? const Color(0xff87959d)
          : switch (biomeForChapter(chapter)) {
              BiomeKind.ocean => const Color(0xffedbe7e),
              BiomeKind.forest => const Color(0xffe4b475),
              BiomeKind.winter => const Color(0xffb9ddea),
              BiomeKind.desert => const Color(0xfff0ad66),
            };
      final curve = _buildSmoothSpline(
        slot,
        slot + 1,
        size.width,
        size.height,
        offset,
      );
      for (final metric in curve.computeMetrics()) {
        final count = (metric.length / 15).round();
        for (var i = count - 1; i >= 0; i--) {
          final t = (i + .5) / count;
          if (spans.any(
            (s) => local + t > s.startSlot - .58 && local + t < s.endSlot + .58,
          )) {
            continue;
          }
          final tangent = metric.getTangentForOffset(metric.length * t)!;
          // Leave clear ground under the upper platform's earned stars.
          if (slot + 1 < reachedSlot &&
              local < chapterSize &&
              tangent.position.dy - (y - extent) < 41)
            continue;
          final seed = slot * 31 + i * 7;
          canvas.save();
          canvas.translate(tangent.position.dx, tangent.position.dy);
          canvas.rotate(
            math.atan2(tangent.vector.dx, -tangent.vector.dy) +
                math.sin(seed) * .095,
          );
          final w = 12 + math.cos(seed) * 2;
          final slab = Path()
            ..moveTo(-w + 4, -6)
            ..lineTo(w - 3, -5.5)
            ..lineTo(w, -2)
            ..lineTo(w - 1, 4)
            ..lineTo(w - 5, 6)
            ..lineTo(-w + 3, 5)
            ..lineTo(-w, 2)
            ..lineTo(-w + 1, -4)
            ..close();
          _relief(canvas, brush, slab, stone, 3);
          canvas.restore();
        }
      }
    }
  }

  // Side wall, sunlit bevel and face share a silhouette. Light falls from
  // the upper left, even where the deck turns back on itself.
  void _relief(
    Canvas canvas,
    Paint brush,
    Path shape,
    Color face,
    double depth,
  ) {
    final bounds = shape.getBounds();
    final edge = Color.lerp(face, const Color(0xff271429), .65)!;
    brush.shader = null;
    canvas.drawPath(
      shape.shift(Offset(1, depth + 1)),
      brush..color = const Color(0x53281718),
    );
    canvas.drawPath(shape.shift(Offset(0, depth)), brush..color = edge);
    canvas.drawPath(
      shape.shift(Offset(0, depth * .6)),
      brush..color = Color.lerp(edge, face, .45)!,
    );
    canvas.drawPath(shape, brush..color = Color.lerp(face, Colors.white, .57)!);
    canvas.save();
    canvas.translate(0, 1);
    canvas.scale(.94, .83);
    brush.shader = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [
        Color.lerp(face, Colors.white, .45)!,
        face,
        Color.lerp(face, edge, .32)!,
      ],
    ).createShader(bounds);
    canvas.drawPath(shape, brush);
    brush.shader = null;
    canvas.restore();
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

        if (!highContrast) {
          final brush = Paint();
          final line = Paint()
            ..strokeCap = StrokeCap.round
            ..style = PaintingStyle.stroke;
          canvas.drawPath(
            bridgePath.shift(const Offset(4, 11)),
            line
              ..strokeWidth = 58
              ..color = const Color(0x55201521)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
          );
          line
            ..maskFilter = null
            ..strokeCap = StrokeCap.butt;
          canvas.drawPath(
            bridgePath,
            line
              ..strokeWidth = 55
              ..color = span.wood
                  ? const Color(0xff562b1a)
                  : const Color(0xff414454),
          );
          for (final metric in bridgePath.computeMetrics()) {
            final n = (metric.length / (span.wood ? 13 : 18)).round();
            final pitch = metric.length / n;
            for (var i = n - 1; i >= 0; i--) {
              final tan = metric.getTangentForOffset((i + .5) * pitch)!;
              canvas.save();
              canvas.translate(tan.position.dx, tan.position.dy);
              canvas.rotate(math.atan2(tan.vector.dx, -tan.vector.dy));
              final w = 28 + math.sin(i * 7) * 1.4;
              final slab = Path()
                ..addRRect(
                  RRect.fromRectAndRadius(
                    Rect.fromCenter(
                      center: Offset.zero,
                      width: w * 2,
                      height: pitch - 2,
                    ),
                    const Radius.circular(2),
                  ),
                );
              final face = span.wood
                  ? (i.isEven
                        ? const Color(0xffc67535)
                        : const Color(0xffde9147))
                  : (i.isEven
                        ? const Color(0xff919baa)
                        : const Color(0xffb6bdc8));
              _relief(canvas, brush, slab, face, 3);
              if (span.wood) {
                canvas.drawLine(
                  Offset(-16, 1),
                  Offset(7 + math.sin(i) * 8, 1.5),
                  line
                    ..strokeWidth = .9
                    ..color = const Color(0x80542619),
                );
                for (final x in [-21.0, 21.0]) {
                  canvas.drawCircle(
                    Offset(x, 0),
                    1.6,
                    brush..color = const Color(0xff583320),
                  );
                  canvas.drawCircle(
                    Offset(x - .3, -.5),
                    .85,
                    brush..color = const Color(0xfff1c489),
                  );
                }
              } else {
                final x = i.isEven ? 9.0 : -9.0;
                canvas.drawLine(
                  Offset(x, -pitch / 2),
                  Offset(x, pitch / 2),
                  line
                    ..strokeWidth = 1.5
                    ..color = railColor,
                );
                for (final x in [-26.0, 26.0]) {
                  canvas.save();
                  canvas.translate(x, -4);
                  _relief(
                    canvas,
                    brush,
                    Path()..addRect(
                      Rect.fromCenter(
                        center: Offset.zero,
                        width: 9,
                        height: pitch - 1,
                      ),
                    ),
                    const Color(0xffacbfd3),
                    7,
                  );
                  canvas.restore();
                }
              }
              canvas.restore();
            }
            if (span.wood) {
              for (final side in [-1, 1]) {
                Offset anchor(double t) {
                  final tan = metric.getTangentForOffset(metric.length * t)!;
                  return tan.position +
                      Offset(-tan.vector.dy, tan.vector.dx) * (side * 29.0);
                }

                for (var j = 0; j < 4; j++) {
                  final a = anchor(j / 4), b = anchor((j + 1) / 4);
                  final mid = anchor((j + .5) / 4);
                  final rope = Path()
                    ..moveTo(a.dx, a.dy - 11)
                    ..quadraticBezierTo(mid.dx, mid.dy + 1, b.dx, b.dy - 11);
                  canvas.drawPath(
                    rope,
                    line
                      ..strokeWidth = 4
                      ..color = const Color(0xff63301a),
                  );
                  canvas.drawPath(
                    rope.shift(const Offset(0, -.5)),
                    line
                      ..strokeWidth = 2
                      ..color = const Color(0xffffcf74),
                  );
                }
                for (var j = 4; j >= 0; j--) {
                  final p = anchor(j / 4);
                  canvas.save();
                  canvas.translate(p.dx, p.dy - 13);
                  _relief(
                    canvas,
                    brush,
                    Path()..addOval(const Rect.fromLTWH(-5, -4, 10, 8)),
                    const Color(0xffd08b48),
                    9,
                  );
                  canvas.drawCircle(
                    Offset.zero,
                    2,
                    brush..color = const Color(0xff99522c),
                  );
                  canvas.restore();
                }
              }
            }
          }
          continue;
        }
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
      final img = GameAssetCache.instance.imageFor(path);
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
      final panel = journeySceneIndex(chapter, section);
      final scenes = journeyScenes(biome);
      final scene = scenes[panel];

      // Move landmarks away from bridges and keep adjacent sections apart.
      final landmarkSlot = switch (template) {
        _ChapterTemplate.glacialBridge => const [4, 16, 20],
        _ChapterTemplate.canyonPass => const [5, 16, 22],
        _ChapterTemplate.ruinTerrace => const [5, 14, 23],
        _ => const [5, 15, 22],
      }[section];
      if (position == landmarkSlot) {
        final diameter = math.min(126.0, size.width * .34);
        drawSprite(scene.landmark, Offset(sideX, centerY), diameter);
        continue;
      }
      if (template == _ChapterTemplate.ruinTerrace && position == 10) {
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
      final inset = biome == BiomeKind.ocean
          ? .26
          : distance < 0
          ? .22
          : .17;
      drawSprite(
        prop,
        Offset(size.width * (onRight ? 1 - inset : inset), centerY),
        distance < 0 ? 48 : 58,
      );
    }
  }

  @override
  bool shouldRepaint(_JourneyWorldPainter oldDelegate) =>
      scroll != oldDelegate.scroll ||
      extent != oldDelegate.extent ||
      palette != oldDelegate.palette ||
      highContrast != oldDelegate.highContrast ||
      highestUnlocked != oldDelegate.highestUnlocked;
}
