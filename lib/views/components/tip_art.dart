import 'package:material_ui/material_ui.dart';

import '../../model/app_themes.dart';
import '../../model/economy.dart';
import '../../model/user_preferences.dart';
import '../../ui/art/game_assets.dart';

/// Per-tip rendering metadata so every cosmetic tip shares a consistent
/// upright scale and visual footprint relative to the path.
final class TipRenderSpec {
  const TipRenderSpec({this.scale = 1.16, this.anchor = Offset.zero});

  /// Visual scale multiplier relative to the base tip radius.
  final double scale;

  /// Optical correction in fractions of the artwork radius. The path is
  /// anchored to the character's meaningful contact point rather than the
  /// transparent image bounds (notably the rabbit's ears).
  final Offset anchor;
}

const _defaultTipSpec = TipRenderSpec();

const tipRenderSpecs = <PathTip, TipRenderSpec>{
  PathTip.classic: TipRenderSpec(scale: 1.14),
  PathTip.turtle: TipRenderSpec(scale: 1.14),
  PathTip.rocket: TipRenderSpec(scale: 1.16),
  PathTip.bee: TipRenderSpec(scale: 1.14),
  PathTip.dragon: TipRenderSpec(scale: 1.16),
  PathTip.phoenix: TipRenderSpec(scale: 1.16),
  PathTip.cat: TipRenderSpec(),
  PathTip.crystal: TipRenderSpec(),
  PathTip.dog: TipRenderSpec(),
  PathTip.fox: TipRenderSpec(),
  PathTip.frog: TipRenderSpec(),
  PathTip.ghost: TipRenderSpec(),
  PathTip.panda: TipRenderSpec(),
  PathTip.penguin: TipRenderSpec(),
  PathTip.rabbit: TipRenderSpec(anchor: Offset(0, -0.14)),
  PathTip.robot: TipRenderSpec(),
  PathTip.star: TipRenderSpec(),
  PathTip.ufo: TipRenderSpec(),
};

TipRenderSpec tipSpecFor(PathTip tip) => tipRenderSpecs[tip] ?? _defaultTipSpec;

bool _isHighContrast(BoardPalette palette) =>
    palette == BoardPalette.palettes[PathwiseTheme.signal] ||
    palette == BoardPalette.palettes[PathwiseTheme.amoledCarbon];

/// Paints the equipped [PathTip] upright at [center] using its production WebP
/// artwork. High Contrast themes receive an accessible luminous halo ring
/// around the artwork.
void paintPathTip(
  Canvas canvas,
  Offset center,
  double radius,
  PathTip tip,
  BoardPalette palette,
) {
  final highContrast = _isHighContrast(palette);
  final spec = tipSpecFor(tip);
  final drawRadius = radius * spec.scale;
  final artworkCenter = center + spec.anchor * drawRadius;

  if (highContrast) {
    canvas.drawCircle(
      artworkCenter,
      drawRadius * 1.04,
      Paint()
        ..color = palette.canvas
        ..style = PaintingStyle.fill,
    );
    canvas.drawCircle(
      artworkCenter,
      drawRadius * 1.04,
      Paint()
        ..color = palette.accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = radius * 0.14,
    );
  }

  final raster = GameAssetCache.instance.imageFor(tipAssetPath(tip));
  if (raster != null) {
    final src = Rect.fromLTWH(
      0,
      0,
      raster.width.toDouble(),
      raster.height.toDouble(),
    );
    final dst = Rect.fromCircle(center: artworkCenter, radius: drawRadius);
    final paint = Paint()..filterQuality = FilterQuality.high;
    canvas.drawImageRect(raster, src, dst, paint);
  }
}

/// Square catalogue/preview widget for any [PathTip].
class TipArtwork extends StatelessWidget {
  const TipArtwork({
    required this.tip,
    required this.palette,
    this.concealed = false,
    this.showContrastRing = false,
    super.key,
  });

  final PathTip tip;
  final BoardPalette palette;
  final bool concealed;
  final bool showContrastRing;

  @override
  Widget build(BuildContext context) {
    final highContrast = showContrastRing && _isHighContrast(palette);
    final shadowColor = Color.lerp(palette.tile, palette.ink, .28)!;
    final img = Image.asset(
      tipAssetPath(tip),
      fit: BoxFit.contain,
      gaplessPlayback: true,
      color: concealed ? shadowColor : null,
      colorBlendMode: concealed ? BlendMode.srcIn : null,
    );
    final Widget badge = !highContrast || concealed
        ? img
        : DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: palette.accent, width: 2),
            ),
            child: Padding(padding: const EdgeInsets.all(3), child: img),
          );
    return Semantics(
      image: true,
      label: concealed ? 'Undiscovered path tip' : '${tip.label} path tip',
      child: badge,
    );
  }
}
