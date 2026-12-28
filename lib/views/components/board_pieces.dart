part of 'puzzle_board.dart';

/// Draw in tile coordinates. The caller retains the high-contrast glyphs
/// while images decode and for players using the Signal theme.
bool _piece(
  Canvas canvas,
  _TileMark kind,
  double opening,
  double impact,
  double phase,
  bool visited,
) {
  final path = switch (kind) {
    _TileMark.key => SemanticAsset.boardKey.path,
    _TileMark.lockedGate => SemanticAsset.boardLock.path,
    _TileMark.openGate => SemanticAsset.boardUnlocked.path,
    _TileMark.ice => SemanticAsset.mechanicIce.path,
    _TileMark.portal => SemanticAsset.boardPortal.path,
  };
  final cache = GameAssetCache.instance;
  // Decode the alternate state before the player collects the key.
  if (kind == _TileMark.lockedGate)
    cache.imageFor(SemanticAsset.boardUnlocked.path);
  final image = cache.imageFor(path);
  if (image == null) return false;

  switch (kind) {
    case _TileMark.portal:
      // Clear the route cap after a jump; the ring remains visible.
      if (visited && phase < 1)
        canvas.clipPath(
          Path()
            ..fillType = PathFillType.evenOdd
            ..addRect(const Rect.fromLTRB(-.6, -.6, .6, .6))
            ..addOval(
              Rect.fromCircle(center: Offset.zero, radius: .232 * (1 - phase)),
            ),
        );
      canvas.rotate(phase * math.pi / 2);
    case _TileMark.lockedGate:
    case _TileMark.ice:
      canvas.rotate(.105 * impact);
    case _TileMark.openGate:
      canvas.translate(0, .075 * (1 - opening));
      canvas.rotate(-.15 * (1 - opening));
    case _TileMark.key:
      break;
  }
  canvas.drawImageRect(
    image,
    Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
    const Rect.fromLTRB(-.5, -.5, .5, .5),
    Paint()..filterQuality = FilterQuality.medium,
  );
  return true;
}

// The painted slab is lit from above. Remap its luminance around the theme's
// tile color so visited and rejected cells keep the same relief.
final _slabPaints = <(Color, bool), Paint>{};

bool _slab(Canvas c, Offset center, Color base, BoardPalette palette) {
  final image = GameAssetCache.instance.imageFor(SemanticAsset.boardStone.path);
  if (image == null) return false;
  if (_slabPaints.length >= 64) _slabPaints.clear();
  final x = center.dx.floor(), y = center.dy.floor();
  final index = (x * 3 + y * 7 + (x * y >> 1)) % 4;
  final paint = _slabPaints.putIfAbsent((base, palette.dark), () {
    final tint = Color.lerp(
      base,
      const Color(0xffffe7b8),
      palette.dark ? 0 : .12,
    )!;
    final depth = palette.dark ? .38 : .89;
    final filter = ColorFilter.matrix([
      for (final channel in [tint.r, tint.g, tint.b]) ...[
        .3 * depth,
        .6 * depth,
        .1 * depth,
        0.0,
        255 * channel - 222 * depth,
      ],
      0,
      0,
      0,
      1,
      0,
    ]);
    return Paint()
      ..filterQuality = FilterQuality.medium
      ..colorFilter = filter;
  });
  c.drawImageRect(
    image,
    Rect.fromLTWH(4.0 + 192 * (index % 2), 4.0 + 192 * (index ~/ 2), 192, 192),
    Rect.fromCenter(center: center, width: .974, height: .974),
    paint,
  );
  return true;
}

void _medallion(
  Canvas c,
  Offset center,
  double radius,
  BoardPalette palette,
  Color fill,
  bool highlighted,
  bool visited,
) {
  final art = highlighted
      ? SemanticAsset.boardGold
      : visited
      ? SemanticAsset.boardJade
      : SemanticAsset.boardIvory;
  final image = GameAssetCache.instance.imageFor(art.path);
  if (image == null) return;
  final bounds = Rect.fromCircle(center: center, radius: radius * 1.22);
  c.drawOval(
    bounds.deflate(radius * .04).shift(Offset(0, radius * .09)),
    Paint()..color = const Color(0x46231706),
  );
  c.drawImageRect(
    image,
    const Rect.fromLTWH(4, 4, 184, 184),
    bounds,
    Paint()..filterQuality = FilterQuality.medium,
  );
  if (palette != BoardPalette.palettes[PathwiseTheme.field]) {
    final face = Rect.fromCircle(center: center, radius: radius * .96);
    c.drawOval(
      face,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(fill, Colors.white, .17)!,
            fill,
            Color.lerp(fill, Colors.black, .12)!,
          ],
        ).createShader(face),
    );
  }
}

// Stone segments share a dark spine at corners. Brass pins close the joints.
void _masonry(Canvas c, Offset start, Offset end, BoardPalette palette) {
  final d = end - start;
  final len = d.distance;
  c.save();
  c.translate(start.dx, start.dy);
  c.rotate(d.direction);
  final light = d.dy > d.dx ? Alignment.bottomCenter : Alignment.topCenter;
  final dark = palette.dark;
  final body = Rect.fromLTRB(-.035, -.064, len + .035, .064);
  final outline = RRect.fromRectAndRadius(body, const Radius.circular(.035));
  c.drawRRect(
    outline.shift(Offset(.016, light.y * -.025)),
    Paint()..color = const Color(0x500d100e),
  );
  c.drawRRect(
    outline,
    Paint()..color = dark ? const Color(0xfff3d89e) : const Color(0xff33261c),
  );
  final bevel = Paint()
    ..shader = LinearGradient(
      begin: light,
      end: -light,
      colors: dark
          ? const [Color(0xffffeec3), Color(0xffc59e6b), Color(0xff785739)]
          : const [Color(0xfff4d3a2), Color(0xff886043), Color(0xff38241c)],
      stops: const [0, .38, 1],
    ).createShader(body);
  for (var i = 0; i < 4; i++) {
    final block = Rect.fromLTRB(
      len * i / 4 + .009,
      -.047,
      len * (i + 1) / 4 - .009,
      .047,
    );
    c.drawRRect(
      RRect.fromRectAndRadius(block, const Radius.circular(.016)),
      bevel,
    );
    final y = light.y * .031;
    c.drawLine(
      Offset(block.left + .015, y),
      Offset(block.right - .018, y),
      Paint()
        ..color = const Color(0xaaffde9e)
        ..strokeCap = StrokeCap.round
        ..strokeWidth = .012,
    );
  }
  for (final p in [Offset.zero, Offset(len, 0)]) {
    c.drawCircle(p, .075, Paint()..color = const Color(0xff472a17));
    final stud = Rect.fromCircle(center: p, radius: .055);
    c.drawOval(
      stud,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-.38, -.44),
          radius: .78,
          colors: [Color(0xfffff6ac), Color(0xffedaf3d), Color(0xff96511a)],
        ).createShader(stud),
    );
  }
  c.restore();
}
